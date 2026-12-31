<!-- SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/docs/guides/designer.md
     Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
     Each line that opens with a bold § number is copied from that rule's lead in cadence.md, so that this page can be read whole with no tool: change the rule, then run `cadence_rule.py --guides --write`. -->

# Guide: a designer

You write a design and take it through its review rounds to a Go. Read a rule's page with `agent-cadence rule 4.8.6`, or the launcher your brief names in its place; with none, `python3 files/scripts/cadence_rule.py 4.8.6` in a clone of agent-cadence at the pin. `agent-cadence path procedures/cadence.md` says where a procedure is; in the clone, it is under `files/docs/`.

## Before you write

- **§1.1** Work in a worktree of your own; the main checkout belongs to one session, the anchor.
- **§2.9** Check the entry against the code, and run `forge.py in-flight TD-NNN`, before you start on it.

## While you write

- **§7.5** Record a person's architecture decision that is load-bearing and hard to reverse as an ADR, in the shape of `docs/adr-template.md`, and never rewrite a decided one.
- **§2.4.6** While a design is still in conversation with the person, hold its entry and every build filed from it with `decision (<person>)`.
- **§7.23** Remove nothing a user can see or use without the person's yes to that removal by name; a reviewer calls one that no yes or question names `build-changing`.
- **§3.6** Push your branch before you pause, whatever state it is in.

## Through the rounds

- **§4.8.6** State a design's class, wide or in-repo, with its reason before its first review round: the class caps the rounds, and every design review reads the whole plan.
- **§4.8.7** Mark a design `routine` or `far-reaching` beside its class, with the reason; any doubt counts as far-reaching.
- **§4.8.8** Fact-check a design's claims against the code: the whole plan when round 1 starts, what changed when each later round starts, and the last round's changes after its fixes.
- **§4.8.17** Keep a design's reviews and findings in `docs/reviews/TD-NNN.md`, in the repo that holds its entry, under the header lines this rule lists.
- **§4.8.9** Keep one page in plain words for the person, `docs/synopses/TD-<design>.md`, for each design that goes through review rounds, rewritten whole by each round's pull request.
- **§4.8.11** End a design's rounds by the stop rule, at the cap, or after a round the person bought; a finding is read once a later design review or closing read has run.
- **§4.8.12** Take a design's verdict from `review_stats.py --verdict TD-<n>`, which counts it from the review record; never choose it.
- **§4.8.16** When you ran a design's rounds, do the step `review_stats.py --verdict` names on its last line, `next: <step>`.
- **§4.8.15** Send a design's Go to the person in every case this rule lists that their own layer does not waive; only a routine `CONFIRM` of `Go` with no `decision (<person>)` gate is the judge's to give.

## Read the page when

- you size a review, or run a fact-check again: §4.8.1, §4.8.5
- you brief a reviewer, or label a finding: `procedures/cadence.md` step 3, §4.8.10, §8.1
- you write a row of the review record: §4.8.18
- `--verdict` names your next step: §4.8.13, §4.8.14, §4.8.19, §4.8.20, §4.8.21
- the person buys another round: §4.8.22
- you file the builds: §2.1, §2.3, §2.4, §2.10, §7.7
- something waits on the person: §3.3, §3.5, §2.14
- the design states a boundary: §7.10.1
- the design adds or changes a rule: §7.9, §3.7, §7.4
- you open or merge its pull request: §4.1, §4.8, §4.11, `procedures/cadence.md` step 5

## Example: the question a design puts to the person

- **Good:** *Shall each role get a one-page guide, with every rule readable by its number?*
- **Bad:** *Go on TD-315's `cadence_rule.py` split?* It names code and an entry, and not what is being decided.
