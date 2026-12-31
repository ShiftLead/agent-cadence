<!-- SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/docs/procedures/cadence.md
     Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR. -->

# Cadence — check a PR against cadence.md §1–§5 before merging

Thin wrapper around `scripts/check_cadence.py` — never reimplement its rows here. The script
is a **detector, not a gate** (cadence §7): nothing stops a merge that skipped it, and
that is deliberate — a gate that gets bypassed disables itself. The backstop is
the stranded-work sweep ([stranded-work.md](stranded-work.md)), which runs the same script over the week's merges (`--since 7d`), so a
skipped check is found, not prevented.

**Running it (TD-093):** this file is the procedure, and any agent runs it by reading it and following it. Claude Code also has it as a skill — `/cadence`, `/cadence <n>` or `/cadence week` — whose `SKILL.md` only points here, and so do Codex (`$cadence`) and Gemini CLI, from the same pointer under `.agents/skills/` (TD-127); a tool with no skills needs nothing installed. Asked about a PR number, check that PR; asked about the week, run `--since 7d`; otherwise the current branch's PR.

## Steps

The commands are GitHub's (`gh`), with GitLab's (`glab`, a PR is a merge request, `!N`) beside them (cadence.md §4.14). The script asks through `scripts/forge.py`, which has a GitHub and a GitLab backend (TD-104): on any other forge its PR rows say *PRs not checked* (TD-098), and a GitHub or GitLab under another host name sets `forge = "github"` or `"gitlab"` in `docs/cadence.toml` (cadence.md §9.18). A repo on Bitbucket, Gitea or Forgejo may set `"bitbucket"` or `"gitea"` (Forgejo's value too): the line then names that forge, and its PRs are still not checked. On GitLab the `ci` row reads the pipelines on the head commit, and one that failed with no jobs (it never ran) is *unknown*, not red. So is one whose failed jobs GitLab never started, for want of compute minutes or of a runner, the person's to fix; the row names which (TD-470). Either is red when a job that ran, a trigger job or a commit status on it failed too, or when those could not be read, which the row says. On GitHub a job Actions refused to start (*The job was not started because recent account payments have failed or your spending limit…* — the account's billing, the person's to fix) is reported as a failure; the row reads that run's annotation and says *unknown*, naming the reason, not red (TD-115). **On an open PR whose base branch requires checks** (GitHub's branch protection or a ruleset's *required status checks*, TD-178) the row judges those and the `cadence/precheck` status only, as ShiftLead's `done --pr` does: a required check that never reported is *unknown*, and a run nothing requires that failed or still runs is named after the verdict, never in it. **Where `cadence/precheck` is the only check required** (TD-426), every run is judged, as with nothing required: another check that failed fails the row, and one still running makes it *unknown*. A head with no `cadence/precheck` status is *unknown* there, whether or not the repo sets `precheck`, and whatever else is red. With nothing required — a private repo on a plan with neither feature among them — or on GitLab, every run is judged; a required set that cannot be read is *unknown*. A merged PR is judged on every run.

**No forge** (`forge = "none"` in `docs/cadence.toml`, cadence.md §4.9, TD-105): there is no PR, so `--pr` exits 2. Run the review the same way, put the `cadence-review:` line (step 3's form) in the squash commit's body, and land it on the default branch; `python3 scripts/check_cadence.py --since 7d` then reads every commit from git, and a commit with neither that line nor a carve-out fails.

1. Find the PR: the current branch's (`gh pr view --json number`; GitLab: `glab mr view -F json`, its `iid`), or the number you were
   given. The week means `--since 7d` (report only; the precheck and steps 3–5 do not apply); its
   **Direct commits** section lists what reached main with no PR — only §4's carve-outs pass.
2. **The cheap rows first (TD-244):** after the review — step 3 says how; its `review` row fails until
   the evidence comment is posted — and its fixes are pushed, run
   `python3 scripts/check_cadence.py --pr <n> --structural`: the rows that need no precheck (`pr`,
   `review`, `base`, `ledger`, `board`, `gates`, `sources`, `person`, `reach`), in seconds. Fix any fail now —
   each names the command or line that cures it — since a fix moves the head and a precheck on the old
   head is spent; its pass merges nothing. **Right after a push, add `--expect "$(git rev-parse HEAD)"`** (TD-379):
   without it the run may judge the previous head and repeat its fails. The first line names the head judged;
   exit 3 with a `head` row names two shas, and nothing was judged: on an open PR, run it again once the forge has the push.
   **The repo's precheck (TD-117, cadence §4.12):** when `python3 scripts/cadence_config.py get precheck`
   prints a command, run `python3 scripts/precheck.py --pr <n>` next, on every head you mean to merge.
   It runs that command in a clean worktree at the PR's head and records a `cadence/precheck`
   commit status there (no CI minutes); exit 1 is a failed check — fix it, push, run it again;
   3 is a pass the forge would not record, which the `ci` row cannot see — say in the PR that
   it passed and on what. GitHub and GitLab both record it (GitLab since TD-118). **Right after a
   push, pass `--expect "$(git rev-parse HEAD)"`** (TD-186): the forge names the new head seconds
   later, and without it a precheck in the same breath tests the previous head. Without it, it
   still waits up to 30s while origin's branch is ahead of the PR's head, then exits 2 naming both shas; its last lines
   name the full sha it tested — read it. **An exit 2 after a wait for a suite slot** (TD-357) means the PR
   changed meanwhile and nothing ran; its line says how: the head moved (run it on the new head), or the
   PR was merged or closed (nothing to run).
   Then run `python3 scripts/check_cadence.py --pr <n>` and read every row. Exit 0 = every row
   pass or n/a; 1 = a fail; 2 = nothing could be checked (no forge CLI such as `gh`, a CLI error, no PR);
   3 = no fail, but a row is `unknown` — evidence the forge could not give (CI still running, every
   check skipped, a deleted head's check runs, a rate limit, a precheck required and not recorded on
   the head). Say so, never call it a pass; a CI still running is waited on as step 5 says.
3. **`review` fails and no review has been done:** do it now — an independent agent on the
   repo's review model (`python3 scripts/cadence_config.py get review-model --first`; default
   `sonnet`, cadence §9.18; a doc-only PR's fact-check runs on `get fact-check-model`), started however your tool starts another agent on a chosen
   model (a subagent, or a separate session) and never the session that wrote the diff, reviews the diff for correctness (code) or fact-checks it
   against the repo (docs). **Where the setting names your own model, or one your tool cannot start** (cadence §4.8): use the others it
   names (`get review-model` with no `--first` prints the list, and a fact-check tries that list too, after `fact-check-model`'s own value), else your tool's nearest model stronger than your own, else the nearest weaker. Only where your tool can start no other, or refuses the one
   chosen, start a fresh agent on your own model, and mark the comment's line as below. `your-own-model` from `get` means
   the same: start the agent without naming a model (cadence §9.18). **Its prompt opens with the reviewer's guide (TD-319):** *read the file
   `agent-cadence path guides/reviewer.md` prints* (with no launcher, `files/docs/guides/reviewer.md` in a
   clone of agent-cadence at the pin) *and work by it*; what follows goes after that. **Where it reads, and what it re-derives (cadence §4.8.2, §4.8.3, TD-136):** it reads
   refs (`git show`/`git diff` on the head commit) or its own detached worktree pinned to the head,
   never your tree or the anchor, and compares against the base in its own worktree, never by stash
   or checkout — and you leave its tree alone until it reports; the prompt names the change's
   load-bearing claims, marks which figures are unchecked, and asks for each to be re-derived and
   its premise tested, not only the diff read; a code PR's prompt also says *look for a second copy
   of a rule, as cadence.md §4.8.4 and §7.9 say, and name the other place* (TD-314), and
   *break the change, run the tests that cover it and name each break none catches (never on a
   fork's pull request, which is read and not run, §4.12.3); look for a failure that reads as success
   and for anything left stale, as cadence.md §4.8.23 says; a bug's fix with no test that fails
   without it is `build-changing` unless the pull request says why no test can hold it and how it was
   checked* (TD-316; in words and not by its number alone, since a reviewer may not open the page); with more than one reviewer model (`get review-model`
   prints the ordered list), each round is one pass through the list, one review at a time in its
   order, each review's fixes committed before the next. **A design plan's rounds** (cadence
   §4.8.6, §4.8.11) ask for each round from the same list, the fact-checks from
   `fact-check-model`, and stop by the stop rule, at the cap or after a bought round — `get design-rounds` for an in-repo
   plan, `get design-rounds-wide` for a wide one — each review a row of the design's record file's Reviews table — the exact model and the tokens the runner reports — and each finding a row of its findings table (`docs/reviews/TD-NNN.md`, cadence §4.8.18). Each design review's prompt gives it the findings table and asks it to name each finding it reopens by its id (`reopens F<n>`); copy that into the finding's status and keep it there once the finding is applied or rejected (`applied: … (reopens F19)`). How the rounds end is the last part of this step, *Ending a design's rounds*. **Its prompt names the verdict words:** *end your report with
   `cadence-review: <SHIP|FIXED|BLOCK> · <your model> · <code|docs> · <n> findings` — SHIP,
   FIXED or BLOCK and no other word; SHIP when every finding is minor, BLOCK only for one that must be
   fixed and read again; label each finding `build-changing` or `minor` (cadence §4.8.10)*. A reviewer asked in its own words writes its own
   (`CLEAN`), which the row never reads as a review: it fails naming the word, and the cure is a
   new comment (TD-116). **One round for a change that adds no mechanism and alters no rule**
   (a wording, a constant, a comment, a rename); iterated rounds are for a new or changed mechanism
   or rule (cadence §4.8.1, TD-123). **A minor-only fact-check is re-run at most once** (a doc PR's or a design's, cadence §4.8.5, TD-247): fix its findings and run it once more over the changed lines only; minor-only again, apply and record them, and stop. A build-changing finding is fixed and run again until none is left. Fix the findings, re-verify, and then post the evidence comment (§4; on GitLab the same body through `glab mr note <n> -m`, which glab 1.123 marks deprecated but runs; a fine-grained token needs the notes permissions):

   ```
   m=$(head -n1 "${AGENT_MODEL_FILE:-/dev/null}" 2>/dev/null); m=${m:-${AGENT_MODEL:-}}
   if [ -n "${AGENT_NAME:-}" ]; then sig="— $AGENT_NAME${m:+ ($m)}"; else sig="— $(git config user.name)"; fi
   gh pr comment <n> --body "$(cat <<'MSG'
   cadence-review: FIXED · sonnet · code · 3 findings
   - <finding 1 and what changed>
   - ...
   MSG
   )

   $sig"
   ```

   (GitLab: `glab mr note <n> -m "…"`, the same body, `$sig` included.) First line exactly in that shape — `SHIP` (merge; any findings are minor, fixed
   first, and it is not a `BLOCK`), `FIXED` (findings fixed before merge), or `BLOCK` (do not merge) — then `<reviewer model>` (the model that actually reviewed; where that is your own model, you write `<model> (its author's model)`, whatever the reviewer's report says, with `unknown` for a model you cannot tell, cadence §4.9), `<code|docs>`,
   `<n> findings`, separated by ` · `. Findings in prose below, and the comment's last line signs it (cadence §4.9, TD-211): `— <AGENT_NAME> (<adapter>/<model>)`, the model the first line of `$AGENT_MODEL_FILE` else `$AGENT_MODEL` (§9.9's sources, without its checks), or `— <user.name>` from a person's shell — the forge shows only the shared account. A late evidence comment is signed the same way. **Never edit the comment
   afterwards** (an edit after the merge fails the row: the forge stamps `updated_at`). Post a
   new comment if there is more to say. The script's `REVIEW_RE` reads this line — the two
   are a parity pair (cadence §7): change the shape in both or in neither. It reads it on
   any line of the comment, the last if several (TD-087), so a report that ends with its
   verdict still counts — but write it first.

   **Ending a design's rounds (cadence §4.8.16, TD-281).** The session that ran the rounds does
   each step and writes each line named, and `python3 scripts/review_stats.py --verdict TD-<n>`
   prints the next step as its last line, `next: <step>` — follow the script, not memory. After each
   write of the record's rows, `python3 scripts/review_stats.py --tally TD-<n> --write` regenerates its
   tallies (TD-247): never count by hand, and tell a fact-check not to judge them. Each round's PR, last,
   rewrites the design's synopsis whole, `docs/synopses/TD-<n>.md` (its shape: cadence §4.8.9, TD-249).

   1. After each round's last review is recorded: `review_stats.py --verdict TD-<n> --after-round`.
      `next: continue` — run the next round; `next: hold` or `next: end` — go to 2.
   2. The closing fact-check, fix-then-check (a minor-only result re-run at most once, over the
      changed lines): its rows and fixes. Its prompt also names the synopsis, to be read whole against
      the design: it says nothing the design does not, and leaves out none of the choices the person
      would weigh; a finding about the synopsis alone is `minor`. A fix, here or after the closing
      read, that changes what the synopsis says is carried into it in the same commit.
   3. `--verdict` (after 2, 4 and 5), and do what its `next:` names:
      - `closing-read` — the closing read: one review, on `get review-model`'s last model, of
        only the unread build-changing findings (an applied one's plan diff since the review that
        raised it, a rejected one's reason and the text it concerns); a `closing-read` row under
        the last round, its findings and fixes; then 3. Never after a bought round: there
        `--verdict` prints `item`, and the item lists the unread findings.
      - `judge` — the judge, by the prompt below: a fresh agent on `get review-model`'s last
        model, or the seat your repo's own rules name, never the session that ran the rounds nor
        one of the design's reviews. Write a `judge` row under the last round (its model,
        or `?` for a seat whose model is not reported), and its line verbatim in the header's
        `Verdict:`, after the counted verdict it judged and the judge's `R<n>`
        (`Verdict: Go (R12) · cadence-judge: CONFIRM · reach routine · …`); then 3. A run whose
        reply has no valid line is still a row; a second judge run on the same verdict sends it
        to the item.
      - `go` — only ever after a design that has had no item (an item leaves the person's gate on
        the entry, so a later routine Go meets it and goes to the item): file the builds unblocked, each `Part of` the design, the fixes no review has read
        in the Fix of the build each concerns (*fixed, not reviewed; the builder checks it*); write
        `Go by: judge` (or `judge (<seat>)`) and `Decided:`, and a Log line on the design's entry
        (`ledger.py note TD-<n> "…"`).
      - `item` — **in a moved repo** (its ledger declares `Ledgerboard: 4`, cadence §3.3): if the design's entry
        already asks this question and no answer stands on it, nothing: it is up. Otherwise file the builds the first time, each
        `Part of` the design (on a later question, bring the filed ones into line instead), with the unread fixes in them, as below; drop a bought round's entry from its Blocked by and each covered build's
        (`ledger.py set TD-<n> --blocked-by "<what else is there>"`, the gate kept where it still stands) and archive that entry; then ask on the design's entry,
        `ledger.py ask TD-<n> --file <file>` (cadence §3.3.9): the Ask, its Context opening with the synopsis's path,
        the review record's beside it, then what §4.8.19 lists, the three Answers, `**Lifts:** Go`, and `**Covers:**` with every held
        build, which gives each the gate. **In any other repo**, if an open board item's Context already names `TD-<n> decision (<person>)`
        (`scripts/board_edit.py list --board docs/user_attention --json`), nothing: the item is up. Otherwise, if the
        design's entry has no `decision (<person>)` gate — or its Blocked by still names a
        bought round's entry (TD-291), which this write drops and whose entry you archive — write the
        gate and its new `**Ask:**` first
        (`ledger.py set TD-<n> --blocked-by "<its other blockers>, decision (<person>)" --ask <file> [--context <file>]`,
        the Ask one line and its context in the Context file;
        `--blocked-by` replaces the field), the person one the board's `People:` line holds; file
        the builds held the first time (on a later item, bring the filed ones into line instead), with the unread fixes in them, as below;
        then raise the end-of-rounds item (§4.8.19, §4.8.20) through `board_edit.py add … --kind decide`, its
        detail's context opening with the synopsis's path, the review record's beside it. **In either**, before
        you ask, each fix no review has read is in the Fix of the build it concerns (*fixed, not reviewed; the builder
        checks it*), and the mark is off a fix a review has read since (§4.8.20): no session may be sent after the `Go`. Where the item is up already and its builds lack such a fix, put it in now. A
        recommended `Hold: <note>` stands first with no default, and Recommended opens `Hold — <why>` (§4.8.19).
      - `revise` — revise the design as the findings show: write `Decided: pending` and the last
        round the Reviews table holds in `Holds:`; the revision's first round opens with its
        fact-check, and step 1 follows its rounds.
      - `round` — run one more round; then 1.
      - `done` — nothing: the design is decided.

   After the item, the session acting on the person's answer adds one line to the record: on
   `Go`, `Go by: <person>` (the name on the answer: the entry's `gate lifted` Log line in a moved repo, the board's
   `Decided:` line in any other) and `Decided:` — when a tool
   took the `Go`, the gate sweep's PR writes the two lines instead (cadence §2.14.5, TD-344); on
   `One more round`, the last round the Reviews table holds in `Bought:`; on `Hold: <note>`, the
   last round in `Holds:` and `Decided: pending`. Then it runs the round (as `round` does) or
   the revision (as `revise` does). A bought round (`One more round`) always runs under an entry
   of its own (`Kind: design-first`, Owner your own lane, claimed by you), never `Part of` the
   design: the PR that files it also adds it to the design's hold
   (`ledger.py set TD-<n> --blocked-by "TD-<round>, decision (<person>)"`), and in a moved repo to each covered
   build's Blocked by, beside what is there, so that a `Go` given meanwhile lets none of them start. At its end, a later
   PR runs `item`, which gives the design its new Ask, drops `TD-<round>` and archives the
   round's entry (cadence.md §4.8.22, TD-291).

   **The judge's prompt is fixed** — fill in the paths, never word the question:

   ```
   You judge how a design's review rounds end (cadence.md §4.8.14). You are independent of
   the design: you never revise it, and you never change the counted verdict.
   Read: the plan <plan path>; its review record <docs/reviews/TD-n.md>; the verdict's output
   <file holding `review_stats.py --verdict TD-n`'s output>; cadence.md §4.8.7's definition of
   far-reaching; and the [far-reaching] table in <repo>/docs/cadence.toml, if it has one.
   Return CONFIRM if you agree with the counted verdict. Return RAISE, with one sentence of reason,
   when: you disagree with it, either way; a rejected build-changing finding's reason does not
   hold up; a later build-changing finding reopens an earlier one on the same topic (the findings
   table's topic column) with no `reopens` written; or a question only the person can settle
   remains (scope, product, cost).
   Read the design's reach yourself: far-reaching if it changes what every session reads, who acts
   or decides for the person, what waits for the person, or something that cannot be undone, or if
   a file the plan says its builds change matches a [far-reaching] glob; otherwise routine. Any
   doubt counts as far-reaching.
   End your reply with exactly one line:
   cadence-judge: <CONFIRM|RAISE> · reach <routine|far-reaching> · <one sentence of reason>
   ```
4. **Any other row fails:** fix the cause, not the row — a `ledger` fail means the TD named
   in the title needs its status line or archive move in this PR (§2; in a split ledger `ledger.py note`/`set` or
   `ledger.py archive`, never a hand edit — §2.12), or — when it says *bad
   field(s)* — that an entry this PR added or changed has a field the reader rejects: run
   `python3 scripts/ledger.py --check --since origin/<default>` and fix what it prints with the command it names (§2.12), or — when it says *left behind* — that this PR moves the ledger to a format another repo's pin cannot read: bump that repo's pin first (§2.12.7); `gates` means a question or a step for the person went or came without what §3.4.3 asks: in a moved repo end it with
   `ledger.py applied` or `found` and write it with `ask` or `step` (where the row says the answer is new in this PR, land the answer first in a PR of its own, unless it has landed since, then merge the default branch into this one, keeping this branch's side of the conflict in the entry's file: §3.5.8), in any other mend its board item, and where it says the default branch has changed since a move was made, or that this repo has moved, rebase as §3.4.3 says; `board` means an item line this PR
   changed is not one the writers would write (§3.4, TD-206), or in a moved repo that a new item is no note: put that on its entry (§3.3), else redo it with the command the row names
   (`board_edit.py add`, `done`, `decide`, `fmt` …) rather than hand-fixing the line; `pushed` means
   commits exist only on this machine (§3); `worktree` after a merge means scratch or
   unlanded commits are sitting in the worktree (§1); `base` means the PR targets a branch
   other than the default — retarget it (`gh api -X PATCH repos/{owner}/{repo}/pulls/<n> -f base=main` — not
   `gh pr edit --base`, which fails on gh 2.46, TD-143; on a company host that ssh reaches at a bare address, this and step 5's `gh pr merge` need the two variables §9.18.3 names; GitLab: `glab mr update <n> --target-branch main`)
   before deleting the old base, which would close the PR for good — or, for a stack you
   meant, add a `cadence-stack: <why>` line to the PR body (§1).
5. Merge only on exit 0, through this line, run whole as one command (TD-233, cadence §4.2): the gate hands the merge what it
   saw (`--trailers`), `forge.py squash-message` composes the squash from it and merges nothing, and the merge stays the
   forge CLI's own command, so whatever guards a merge by that command still sees it. GitHub:

   ```bash
   m=$(mktemp -d); python3 scripts/check_cadence.py --pr <n> --trailers "$m/gate"; python3 scripts/forge.py squash-message <n> --gate "$m/gate" --out "$m" && gh pr merge <n> --squash --match-head-commit "$(cat "$m/sha")" --subject "$(cat "$m/subject")" --body-file "$m/body"; r=$?; rm -rf "$m"; (exit $r)
   ```

   GitLab:

   ```bash
   m=$(mktemp -d); python3 scripts/check_cadence.py --pr <n> --trailers "$m/gate"; python3 scripts/forge.py squash-message <n> --gate "$m/gate" --out "$m" && glab mr merge <n> --yes --auto-merge=false --squash --sha "$(cat "$m/sha")" --squash-message "$(cat "$m/subject"; printf '\n\n'; cat "$m/body")"; r=$?; rm -rf "$m"; (exit $r)
   ```

   The `;` after the gate is deliberate: `squash-message` refuses a gate that did not pass by itself, so a failing PR
   reaches no merge. `--match-head-commit` / `--sha` makes the forge refuse a push made between the gate and the merge.
   The line's end removes its temporary directory whatever happened and keeps the merge command's exit status; the
   `(exit $r)` is a subshell because a bare `exit` would close the shell it is pasted into (TD-298).
   Never add `--delete-branch` from a worktree (cadence §1.4); confirm with §1.4's `gh pr view <n> --json state`, which must say `MERGED`.
   On GitLab, confirm with `glab mr view <n> -F json`: conclude nothing until its `state` is `merged`, since glab exits 0
   on any answer GitLab accepts, merged or not. `--auto-merge=false` makes GitLab merge now or refuse; without it, GitLab can
   set the merge request to merge later and the line still exits 0 (TD-473).
   A person merges through the same line from their shell (it writes `Merged-by: <user.name>`).
   Exit 3 is *look*, not *merge*: wait for a running CI and re-run.
   **The wait is one background command, never a poll in the turn (TD-180):** where ShiftLead's `ao` is on PATH,
   `ao pr wait <n> && python3 scripts/check_cadence.py --pr <n>` — it folds the PR's checks into one word and names a
   *conflicting* PR, which runs no checks and which `gh pr checks` prints nothing for (a nonzero exit is
   that word — conflicting, failing, none — to read and act on, never to re-run blind); elsewhere (no ShiftLead, a cloud
   session) the forge's own wait, `gh pr checks <n> --watch` (GitLab: `glab ci status --wait` on the branch; in the
   cloud, the forge's MCP tools), then the check. `ao` is optional: the cadence never requires it.
   A `ci` row that says *too early to call it no CI* or *CI is starting* is the minute after a
   push, before the workflow has registered its run — wait as above, then re-run; it clears by itself. For an
   unknown that will not clear (a rate limit, a workflow that skips everything), find out
   why before merging and say in the PR what you found, then run the whole line again with
   `--unverified "<what you found>"` added to `squash-message` (it writes a `Merge-override:` line; a shell
   variable such as `$m` does not survive between a tool's separate calls). Then re-run with `--pr <n>` once merged if you want the record: the `pr`,
   `review` (created and last edited before the merge) and `worktree` (gone or reapable)
   rows change meaning after the merge.

## What the rows prove, and what they don't

`review` is self-attested: the session that ran the review posted the comment. Green means
the ritual was recorded. An orchestrator that nudges or escalates on this check, and a sweep
that reports a clean week, should say "recorded", not "verified". `pr`'s squash is inferred
from the merge commit having one parent, read from git when this clone holds it (TD-103) — GitHub records no merge method. `deploy` runs the
consumer's own `scripts/cadence_deploy_check.sh <pr> <sha>` if one exists (exit 0 pass,
1 fail, 2 n/a; cadence §5, *adapt per repo*) and is n/a otherwise; where `origin/<default>` has changed the hook since this checkout branched from it
and the copy here is missing or different, it is `unknown` — pull (or rebase) and re-run.

`review` names the **first** `cadence-review:` comment as the review. A later one — your own
`FIXED · <model>` follow-up, before the merge — is listed after it and decides only a standing `BLOCK`.

**A PR that merged with no review** fails `review` for good: do the review now, post the
comment as usual with `(post-merge)` after the findings count, and re-run. The row still says
FAIL, now `acknowledged` (`"acknowledged": true` in `--json`; the run's `"acknowledged"` list
names the PRs with no other fail; a late `BLOCK` is a plain fail — act on it). That is the end state — do not edit or re-post, and do not
treat an acknowledged fail as a second offence.
