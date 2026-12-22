# ADR 2026-12-17: a session loads a one-page guide for its role and reads each rule by its number, from a rulebook that stays one file

**Status:** decided 2026-12-17 by Paul (`Go`). Class: **wide** (it changes what consumers run from the payload, and ShiftLead reads it), cap 6. Reach: **far-reaching** (it changes what every session reads), so the Go was Paul's to give. The rounds ended after four, by the stop rule: build-changing findings of the design reviews were 4, 1, 1, 0 (of the fact-checks 0, 0, 0, 1), each one's fix read by a later review. The counted verdict is **Go** and the judge confirmed it. Record: `docs/reviews/TD-315.md`.
**Date:** 2026-12-17
**Related:** TD-315 (this design), TD-314 and its ADR `2026-12-17-one-home-for-a-rule.md` (a guide is no second home), TD-316 and TD-317 (their rules go in this shape); shiftlead#TD-3452 (loads the guide), shiftlead#TD-3454 (can measure it)

## Context

Figures are of `files/docs/cadence.md` at efca53c, in characters, with a token taken as four characters.

- **What is read.** A session told to read §1 to §4 reads 133,479 characters, about 33,400 tokens, before any work. Ten of ShiftLead's briefs say so.
- **Where the size is.** The file has 93 numbered rules: 90 in §1 to §9 and three in the appendix. 17 of them are over 2,500 characters and hold 72% of the rules' text (134,524 of 187,129). §4.8 alone is 20,750. The other 76 are already short.
- **Two things are mixed in the long ones**: several rules under one number (§4.8 holds the review of a pull request and the whole ending of a design's rounds), and history, reasons and edge cases beside what to do.
- **What is already there to build on.**
  - A pinned tree's words are its own (`launcher/words.py`), so a new word needs no new launcher.
  - `agent-cadence path <name>` prints any file of the pinned `files/docs/`.
  - The layer's reader already takes a number with more parts: `§4.8.2 add:` parses, and an override of §4.8 covers every §4.8.x (`cadence_layer.py`, `RULE_RE`, `known_sections()`, `_within()`).
  - 79 of the 93 rules open with a bold phrase; many of those are a title (*Self-review before merge*) and not an instruction.
- **What reads `cadence.md` today**, all of which must go on working:

  | Reader | What it reads |
  |---|---|
  | ShiftLead `repoconfig.py`, `{cadence_rules}` | the file's path, and *§1–§4* in words |
  | `cadence_layer.py` `known_sections()` | every `## N.` and `**§N.M**` |
  | `tests/test_parity.sh` | templates, tables and sentences in §2 to §4 and §7, some found by the line they stand on |
  | `tests/test_review_tally.sh` | §4.8 as the lines from `- **§4.8**` to `- **§4.9**`, and §4.9 as its one line |
  | `tests/test_cadence_config.sh` | the one line that starts `- **§9.18**` |
  | `tests/test_board_kinds.sh`, `tests/test_cadence_hooks.sh` | a literal in §3.5, and one in §9.12 |
  | `tests/test_launcher.sh`, `agent-cadence path cadence.md`, the seeded `AGENTS.md` | the file's path |
  | scripts' messages, ledgers, layers and briefs, in every repo | the numbers, as words |

- **Paul, 2026-12-17, in short:** yes to a one-page guide; organise the rulebook so a model takes what it needs when it needs it; agent-cadence stands alone, and where that hinders ShiftLead, token cost included, ShiftLead comes first.

## Options

1. **Do nothing.** Every session pays the 33,400 tokens, and a model with a short context may not hold the rules and the work.
2. **Only shorten the rules.** It helps everyone, and a reviewer still reads how the ledger is numbered. It is also the slow, risky part, so nothing is saved until it is done.
3. **A file for each rule.** Easy to fetch, but `cadence.md` must remain for the readers above, so it becomes either a generated second copy or 93 broken references.
4. **One file, read by slices, with a guide for each role** (chosen). A rule's page is its slice of `cadence.md`. Nothing that reads the file today changes, and the saving comes before any rule is reworded.

For a guide's text: **written by hand**, a guide restates rules and drifts from them, and a test can only notice that a rule changed, never that the guide is now wrong. **Copied by a tool from the sentence each rule opens with** (chosen), the words have one home and a test can compare them exactly.

## Decision

Proposed; the question for Paul is whether to build this.

### 1. The rulebook stays one file, and a rule's page is its slice

`files/docs/cadence.md` remains the home of every rule. A long rule is divided into **sub-rules** numbered `§N.M.K`, which follow their parent in the same form. The **page** for a number is that rule's own text.

The grammar, which `cadence_rule.py` alone reads and every test here calls:

- **A rule line** starts at column 0, outside a code fence, with `- **§N.M** ` or `- **§N.M.K** `, where `N` is a section's number or `A`. A rule runs to the next rule line or heading, with its indented lines, tables and fences.
- **A heading** is `##` or `###` at column 0, outside a fence. A section runs from `## N. ` (or `## Appendix`, which is `A`) to the next `## `; a `###` inside it ends a rule and not the section.
- **What is no rule** has no page and is not changed by this design, one move apart: the file's opening paragraphs, any text between a heading and the first rule after it, and the Adoption checklist, which is a procedure. The move: build 3 makes rule §4.14 of two pieces of the opening that bind, so that a guide can name them. They are the whole *Forges* paragraph and, after it, the first paragraph's last sentence (*Repo-specific commands are marked …*). The opening then holds neither.
- Lists are in the file's order, so a sub-rule added later keeps its higher number wherever it stands under its parent.

- A number never moves and is never reused. §4.8 still means what it meant: its own page and its sub-rules. A rule that goes away keeps its line, `- **§N.M** **Retired: see §X.**`
- `tests/fixtures/rule_numbers.txt` lists every number, one a line. The test fails when a listed number has no rule or a rule is not listed, so a number is added there by hand and never taken out.

### 2. A rule opens with its lead

The **lead** is the bold sentence right after the number: one instruction, at most 200 characters, ending in a full stop, true read alone, with no history and no ledger id. It is the `**…**` phrase that directly follows the number, without those markers; backticks stay. It names who acts where that is not any session. *Self-review before merge* becomes *Have another agent review every pull request you wrote, before it merges.* Each rule gets its lead in the build that first needs it (*The builds*, below). Until then its bold opening phrase stands in wherever a lead is printed, or, where no bold phrase directly follows the number, the start of its text, cut at 200 characters with `…`. The form is tested for the rules a guide copies, and for every rule from build 5.

### 3. The word `rule` prints a page

`agent-cadence rule <number>…` runs `files/scripts/cadence_rule.py` from the pinned tree. In this repo and in a checkout with no launcher, the script runs by its path.

- `rule 4.8.2 4.9` prints each page. `§` before a number is allowed.
- A rule with sub-rules prints its page, then one line for each sub-rule: its number and its lead. `rule --whole 4.8` prints the sub-rules' pages too, for a reader sent to §4.8 by an older text.
- `rule 4` prints a section's rules, a number and lead a line, sub-rules indented under their parent. `rule` alone prints every section's heading and number. `A` is the appendix.
- A number with no rule exits 2 and prints that section's list, so the next call can be right. It reads the one file and nothing else, and never the network.

### 4. Five guides, in `files/docs/guides/`

| Guide | For |
|---|---|
| `builder.md` | writes the code, tests or documents of an entry |
| `reviewer.md` | reads a pull request or a design and gives a verdict |
| `designer.md` | writes a design and takes it through its rounds |
| `auditor.md` | looks for problems and files them |
| `session.md` | a person's own session, and any role with no guide of its own |

`agent-cadence path guides/builder.md` prints a guide's path, as for any file. There is no word for it: a launcher of sessions may put the text in its brief or name the file, and both work from the path.

A guide is a payload file, so it opens with the payload's header comment, which also says its rule lines are copied and by what command: the reason §7.9 wants beside a copy. After that it has four parts and nothing else:

1. **An opening** of at most three sentences: the role, and how to read a rule (`agent-cadence rule 4.8.2`; with no launcher, `python3 files/scripts/cadence_rule.py 4.8.2` in a clone of agent-cadence at the pin).
2. **What the role does every time**, under a few short headings (*Before you start*, *What you look for*). Each line is `- **§N.M** <that rule's lead>`.
3. **Read the page when**: lines of the form `- <when>: §N.M, §N.M`, for what the role meets only sometimes. Each number is written out, never a range, and a procedure may stand among them, as `procedures/cadence.md` and a step. The opening of a guide that names one says where it is: `agent-cadence path procedures/cadence.md`, or `files/docs/` in the clone.
4. **An example** where one helps: one good and one bad, short.

**No second home.** The lines of part 2 are copied from the rules by `cadence_rule.py --guides --write`, never typed. `--write` rewrites the text after the number on each line of the form `- **§N.M** …` and touches nothing else. `--guides --check` exits 1, naming each line that differs from its rule's lead, and the test runs it. This is a copy with a reason, as §7.9 asks: a guide must be readable whole, with no tool, and go into a brief as it is. Parts 1, 3 and 4 state no rule. An example that has a reader in this repo (a title, a `cadence-review:` line) is fed to it by the test.

**Who keeps a guide true.** Whoever changes a rule, in the same pull request: a changed lead by `--write`, and a new rule by choosing where it goes. From build 5, when all five guides exist, the test fails while any rule is in no guide's part 2 or 3 and not in `guides/README.md`'s list of *rules in no guide*, each with a few words why (a carve-out only a tool uses). A parent's number in part 3 covers its sub-rules, since its page lists them. In part 2 it stands for itself alone.

`cadence_rule.py`, each guide, `guides/README.md` and `parity-pairs.md` are payload files: the build that adds one adds it to `sync.sh`'s `SYNC_FILES` and to the README's table of file classes.

### 5. Limits, held by a test

- **A guide: 4,000 characters**, about 1,000 tokens. The two drafts below are about 1,600 and 2,400, which leaves room for TD-316's lines.
- **A rule's page: 2,500 characters**, about 625 tokens, counted from its `- **§` to the next rule or heading with trailing blank lines and the last newline left out, and without its sub-rules.

`tests/fixtures/rule_sizes.txt` names the 17 rules over the limit, one line each, `<number> <characters>`. The test fails when a rule over the limit is not listed, when a listed rule is larger than its line says, and when a listed rule now fits, so its line is taken out in the pull request that brings it under. No line is ever added: a split divides until each of its sub-rules fits. The file goes when it is empty, in build 4.

So a builder who reads the guide and ten full pages reads about 7,250 tokens, under a quarter of today's.

### 6. Split first, cut after, never both at once

- **A split** divides a rule and loses none of its words. It adds numbers and leads, and may move a passage whole, since today's text interleaves its topics: the sub-rules stand in number order, whatever order their text had. It cannot drop a statement, so it is quick and goes first. By itself it brings the rules under the limit.
  - **What goes** is only a bold title that a lead replaces, and list punctuation. A bold phrase that is part of its sentence (*One anchor session keeps the main checkout*) stays, and the lead is added before it. A rule with no bold phrase gets its lead the same way. A ledger id, a date or a decision's path that a replaced title held goes in `cadence-rationale.md` under the rule's `### §N.M` heading, which the split adds where there is none.
  - **The proof** compares the words of the text with every lead and title set aside, so that a lead's words cannot stand in for lost ones. The pull request's body holds its output and the reviewer runs it again:

    ```bash
    w() { git show "$1:files/docs/cadence.md" | sed -E 's/^- \*\*§[0-9A.]+\*\* (\*\*[^*]*\*\*)?//' | tr -s '[:space:]' '\n' | sort; }
    comm -23 <(w <base>) <(w <head>)    # words lost
    ```

    The list is empty, or the body explains each word on it (a nested bullet's `-`, a title that itself holds a `*`, a word changed as below); any other word is a defect. A table moved to its own file is compared with that file. The reviewer then reads two things the list cannot show: each divided rule's first bold phrase, in the diff, whether a lead replaced it or it stayed, and each moved passage where it now stands, for a *this* or an *above* that points at the wrong thing. Such a word may be changed, and the body says so.
- **A cut** then shortens a rule to what to do. Its pull request carries a table, kept in `docs/plans/rule-moves/TD-<build>.md`, with a row for each statement of the old text that binds or explains, opening with its first words as they stood, and where it went: the rule, a sub-rule, a tool's message or `--help` (with the test that shows it), `cadence-rationale.md`, `cadence-incidents.md`, or dropped as history. The reviewer reads the old text at the base commit against the table, finds each row's words there and its content where the row sends it, and looks for a statement with no row.

What goes where in a cut: what to do stays; the reason goes to the rationale; what happened once goes to the incidents; a ledger id or date goes to the rationale with its reason; an edge case that a tool refuses goes to that tool's message, **after** the message says what is wrong, the cure and the rule's number. An edge case no tool enforces stays in the rule. So does one that only the vendored `files/scripts/ledgerboard/` enforces, unless its message already says all three: its messages change at ledgerboard and arrive by `vendor_ledgerboard.sh`, never here. The table's row says which case it is.

### 7. The tools' messages

A refusal or failed check in the payload says what is wrong, what cures it, and the rule as `cadence.md §N.M`, with the sub-rule's number once there is one. Many already do. Each cut brings the messages of the tools it touches to this form, the vendored package apart. A test checks that every `§N.M` and `§N.M.K` written in `files/`, `launcher/`, `README.md` and `CLAUDE.md` names a rule; its short list of exceptions holds references to other documents' sections. The vendored package is read too; today the one exception it needs is a §6.2 of another document.

### 8. The priority, in the README

Under *Philosophy and non-goals*, as its second point:

> - **It works alone, and ShiftLead comes first where the two pull apart.** Every rule and tool here runs with no ShiftLead installed. Where a choice would serve that better and cost ShiftLead's sessions more, in tokens read for one, the choice that serves ShiftLead is taken.

### 9. What others do with it

- **ShiftLead** (shiftlead#TD-3452) fills `{cadence_rules}` with a guide in place of §1 to §4. Build 3 leaves a builder's and a reviewer's guide to load, so it need not wait for the rest. On an older pin `path guides/builder.md` exits 2, and its slot keeps §1 to §4. Which of its roles takes which guide is its own choice.
- **A person's layer** needs no change: `§4.8 add:` and `§4.8 override:` cover the sub-rules, and a session is given the layer at its start, as now. `rule` prints the rulebook's text alone.
- **A consumer** changes nothing when it takes the bump. Its `AGENTS.md` is its own, so the change log asks it to name the guide where it now says to read the rules.
- **The seeded `AGENTS.md`** says: read the guide for your role, `session.md` if none fits, and a rule's page when the guide says to.
- **The pull request procedure's reviewer prompt** (`procedures/cadence.md` step 3) names `guides/reviewer.md`, so a reviewer started from any repo has it.
- **This repo's `[far-reaching]`** gains `files/docs/guides/**`.

### The shape of §4.8, the longest rule

The split's sub-rules, in the order they will stand. Passages move whole to their row. The parent keeps who reviews and which model.

| | Holds | | Holds |
|---|---|---|---|
| §4.8.1 | size the review to the change; rounds one at a time; a wording's reasons go in the dated record | §4.8.9 | the synopsis |
| §4.8.2 | where the reviewer reads, and whose tree is left alone | §4.8.10 | labels on findings, and the review record's form |
| §4.8.3 | what is checked (code for correctness, documents against the repo), and what is worked out again | §4.8.11 | when a finding is read, when rounds end, and a recurring topic |
| §4.8.4 | looking for a second copy | §4.8.12 | the counted verdict |
| §4.8.5 | how often a fact-check is run again | §4.8.13 | the closing read |
| §4.8.6 | a design's class and its cap; what makes a round; every review reads the whole plan | §4.8.14 | the judge |
| §4.8.7 | a design's reach | §4.8.15 | who gives the Go |
| §4.8.8 | the fact-checks in a design's rounds | §4.8.16 | following the `next:` line, the end-of-rounds item, and after it |

A sub-rule still over the limit is divided again at the same level, by adding the next free number, in the same pull request: §4.8.10 and §4.8.16 will be, at about 3,400 and 5,100 characters before a cut.

### Two guides, as they would read

These are drafts. They fix the guides' shape and coverage, and a build may reword a lead.

**`reviewer.md`**

> # Guide: a reviewer
>
> You read one change and say whether it should merge. You change nothing. Read a rule's page with `agent-cadence rule 4.8.2`, or the launcher your brief names in its place; with none, `python3 files/scripts/cadence_rule.py 4.8.2` in a clone of agent-cadence at the pin.
>
> ## How you read
> - **§4.8.2** Read the change at its head commit, by refs or in a worktree of your own, never in its author's tree.
> - **§4.8.3** Check code for correctness and documents against the repo, and work out each figure and claim for yourself.
>
> ## What you look for
> - **§4.8.4** In a code change, search the whole repo for a rule the change writes a second time, and name the other place.
>
> ## What you say
> - **§4.8.10** Label each finding `build-changing` when builders would build different things or a statement is false or broken, and `minor` otherwise.
> - **§4.9** Give the verdict on a line of its own, `cadence-review: SHIP | FIXED | BLOCK · <reviewer model> · <code|docs> · <n> findings`.
> - **§4.9.1** Say `SHIP` when every finding is minor, `BLOCK` when one must be fixed and read again, `FIXED` when they were.
>
> ## Read the page when
> - the change is a design in its rounds: §4.8.6, §4.8.8, §4.8.10, §4.8.11, §4.8.13
> - it edits the ledger or the board: §2.3, §2.12, §3.3
> - it writes or changes a rule: §7.9, §3.7
> - it records a decision: §7.5
>
> ## Example
> - **Good:** *build-changing: the plan says the settings file is read once. `client.py:40` reads it again on each call, so a builder would cache the wrong one.*
> - **Bad:** *The part on settings could be clearer.* It names no harm, no place and no label.

**`builder.md`**

> # Guide: a builder
>
> You take one ledger entry to a pull request that is reviewed and ready to merge. Read a rule's page with `agent-cadence rule 2.9`, or the launcher your brief names in its place; with none, `python3 files/scripts/cadence_rule.py 2.9` in a clone of agent-cadence at the pin. `agent-cadence path procedures/cadence.md` says where a procedure is; in the clone, it is under `files/docs/`.
>
> ## Before you start
> - **§1.1** Work in a worktree of your own; the main checkout belongs to one session, the anchor.
> - **§2.9** Check the entry against the code, and run `forge.py in-flight TD-NNN`, before you start on it.
>
> ## While you work
> - **§4.1** Take every change through a branch and a pull request; never commit to the default branch.
> - **§1.3** Base every pull request on the default branch, never on another topic branch.
> - **§2.1** File a ledger entry, with `ledger.py new`, for every problem you find and do not fix here.
> - **§2.12** Change the ledger through `ledger.py`, never by hand where a command does it.
> - **§3.6** Push your branch before you pause, whatever state it is in.
> - **§7.9** Find the rule, check or parser that exists and use it, before you write one.
> - **§7.10** Pin what you learned the hard way with a test, wherever a test can hold it.
>
> ## Before it merges
> - **§4.12** Run the tests and the linter before you open the pull request, and the repo's `precheck` on its head before it merges.
> - **§4.8** Have another agent review every pull request you wrote, before it merges.
> - **§2.6** Move a finished entry to the archive with `ledger.py archive`; the live ledger holds open work only.
> - **§4.11** Leave the merge to the person, unless the repo or their layer says this kind merges without them.
>
> ## Read the page when
> - you file an entry: §2.3, §2.4, §2.11
> - something waits on the person: §3.3, §3.5, §2.14
> - you have your change reviewed, and post the review: `procedures/cadence.md` step 3, §4.9
> - you merge: `procedures/cadence.md` step 5, §4.2, §1.4
> - your change is deployed, or must be looked at later: §5.1, §6.1
> - you write down what you learned: §7.1, §7.13
> - you start another agent: §8.1, §8.2
> - your forge is GitLab, or a command is marked *adapt per repo*: §4.14
>
> ## Example: an entry's title
> - **Good:** *A stopped team's lanes gain work and nothing says so*
> - **Bad:** *`_repo_hold`'s threshold (`> 3`) is untested* It names code, and not what goes wrong.

## The builds

Each is `Part of` TD-315 and is blocked on the one before it. Every build adds its line to `cadence-changes.md` when a session must do something differently.

| | Build | Done when |
|---|---|---|
| 1 | **The reader and the checks.** `cadence_rule.py`, the word `rule`, the number and size fixtures, the citation test, sub-numbers in the parity test's uniqueness check; the README's priority; `[far-reaching]` | any of the 93 rules prints by its number, and the tests hold sizes and numbers |
| 2 | **The reviewer.** Split §4.8 and §4.9 (what each verdict word means becomes §4.9.1); move §7.9's table of parity pairs to `files/docs/parity-pairs.md`, with the tests that read it; `--guides`; `guides/README.md`; `reviewer.md`; the procedure's prompt names it | `reviewer.md` is within the limit, and its test fails when a lead changes |
| 3 | **The builder.** Split the rules of §2 that are over the limit, and §4.2, §4.6 and §4.12; §4.14 from the file's opening, with `procedures/cadence.md`'s pointer to *Forges* changed to it; `builder.md`; mail ShiftLead's designer (`ao msg`) that shiftlead#TD-3452 can start, and that its gate should name this build in place of TD-315, which closes only with build 9 | no rule of §2 or §4 is over the limit, and `builder.md` is within its own |
| 4 | **The other splits.** §3.3, §3.4, §3.5, §3.9, §9.12, §9.18 and §9.19 | no page is over the limit, and the sizes fixture is gone |
| 5 | **The other three guides.** `designer.md`, `auditor.md`, `session.md`; the seeded `AGENTS.md`; every rule has its lead (by the same proof as a split, and divided if the lead takes it over the limit) and its place, and the tests hold both | every role has its guide |
| 6 | **Cut §4** | its table of moves is complete and read |
| 7 | **Cut §2** | the same |
| 8 | **Cut §3** | the same |
| 9 | **Cut §1, §5 to §9 and the appendix** | the same, and TD-315 archives with it |

In every build, a test or script that finds text of `cadence.md` by its line or its words is changed in the same pull request as the text. A build that rewords or moves text also searches the ledgers of the repos on the machine's roster for an open `file-contains` check on `cadence.md`, and neither breaks one that passes nor drops the sentence one waits on (today one, shiftlead#TD-1202, on §2.10 naming ShiftLead's reserve command).

A table that is data is not a rule's page. §7.9's table of pairs is kept whole in its own payload file, and §7.9 says to list a pair there.

## Consequences

- A session must fetch what it needs. One that skips a page its guide names may miss a rule it used to have read, which is what the failed checks' messages and the review are for.
- Changing a rule costs a little more: its lead, the guides' copy, and its place in a guide.
- `cadence.md` gets longer by its numbers and leads before the cuts make it shorter. Nobody is told to read it whole any more.
- Procedures (`files/docs/procedures/`) are steps, not rules. They are outside the limits and are not split here.
- The rationale and the incidents grow with the cuts. No guide sends a session there.
- TD-316's and TD-317's rules take a number, a lead and a place in a guide like any other.

## Revisit triggers

- Reviews keep finding a broken rule whose page the guide named and the session did not read: then that rule's lead belongs in part 2, or its check in a tool.
- shiftlead#TD-3452's measure shows more findings in review with the guides than with §1 to §4, or shiftlead#TD-3454's shows a builder doing worse on the same tasks.
- A guide cannot hold its role's rules in 4,000 characters: then the role is two roles, or the rules are.
- Sessions read the procedures whole for one step: then they need slices too.
