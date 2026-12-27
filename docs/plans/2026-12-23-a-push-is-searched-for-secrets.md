# ADR 2026-12-23: a push is searched for secrets on the machine it leaves; GitHub's paid protection is not bought for it

**Status:** decided 2026-12-23 by Paul: *Go*. With it he asked that a person be told, by something they can answer, where the scan is on and the scanner is not installed: *The question, once for a machine* (section 3) is that addition, written after the rounds and read by the pull request's review alone. Class: **wide** (it changes what consumers run from the payload), cap 6. Reach: **far-reaching** (its build changes `files/docs/cadence.md` and the guides, both in this repo's `[far-reaching]`), so the Go was Paul's to give. The rounds ended after three by the stop rule on a counted **Go**, which the judge confirmed: build-changing findings of the design reviews were 1, 2, 0. Record: `docs/reviews/TD-368.md`; in plain words, `docs/synopses/TD-368.md`. Section 3's *A board item and not a ledger entry* is superseded, for a repo whose ledger declares `Ledgerboard: 4`, by [cadence.md §7.20](../../files/docs/cadence.md) (TD-435).
**Date:** 2026-12-23
**Related:** TD-368 (this design); TD-316 (the design it was split from; what its reviews found about the scan is in `docs/reviews/TD-316.md`); TD-327 (which check goes where, and the forge's own scanning; PR #402)

## Context

- **The gap.** The precheck runs after a push, when a secret is already on the forge. Nothing on a machine looks before one. The three public repos of this machine's roster have GitHub's secret scanning and push protection on. The four private ones have neither.
- **What the paid protection is** (GitHub's documentation and price pages, read 2026-12-23). On a private repo, secret scanning and push protection are *GitHub Secret Protection*: $19 a month for each active committer (one whose commit was pushed in the last 90 days), and only on a Team plan ($4 a month for each user) or an Enterprise one. Push protection for users, free and on by default, covers pushes to public repos alone.
- **Which plans the four private repos are on** (`gh api`, the same day). Three belong to two organizations on the Free plan, which cannot buy it as they are. One belongs to a personal account, for which it is not sold short of an Enterprise with managed users: that repo would have to move to an organization. For the two organizations, three seats between them and one committer in each, the price is $50 a month at the least (3 × $4 and 2 × $19), and $19 more for each further committer.
- **What it catches and misses.** It looks as the push arrives and refuses it, so a refused secret has left the machine and is not in the repo. By default it refuses the token kinds of known providers, Doppler's among them. Private keys and connection strings are refused only once *generic* patterns are turned on. Passwords are refused only by a preview feature billed apart; without it they are at best an alert after the push. A push too large to scan in time goes through, with an alert afterwards. Unless the owner limits it, anyone who may push may pass it by giving a reason.
- **GitLab.** Secret push protection is in the Ultimate tier alone, and a scan that times out lets the push through. The pipeline job is in every tier and looks after the push.
- **What stands in the histories.** betterleaks 2.0.3 over the default branch of each repo of the roster, 2026-12-23, values redacted and none tried at its provider:

  | | commits | findings | commits with one | longest scan |
  |---|---|---|---|---|
  | the four private repos | 5,041 | 35 | 22 | 2.0 s |
  | the three public ones | 7,693 | 14 | 12 | 3.5 s |

  In the private repos one of the 35 is a known provider's token, the kind push protection refuses by default. The other 34 are passwords, connection strings, Kubernetes secrets and keys of no named provider. The ones that did not look like test values, all in one repo, were read by a session of that repo the same day: placeholders, defaults and values since replaced or expired, but for two that are its owner's to look at. What they are is not in this public file. The 14 in the public repos are test fixtures and vendored scripts. The counts leave out what the scanner passes over (*What it does not do*).
- **The scanner.** TD-316's trial of the same day set gitleaks 8.30.1 (security patches only now; 35 s on ShiftLead's history; 6 of 8 planted secrets) beside betterleaks 2.0.3 (its successor, by the same author; 3.9 s; 7 of 8). Both are one MIT binary. betterleaks loads no settings file from the repo it scans, redacts what it prints, and asks no provider about a key unless told to. Its exit code is 1 for a finding and for most errors, so only its JSON report tells them apart. The eighth secret was a Doppler service token: its Doppler rule knows personal tokens alone.
- **A prototype of the scan below** was run on 2026-12-23 in a made repo, with the real scanner: 0.3 s for one commit, on a machine whose load average was 23. It refused a password, a password in a commit message, and a Doppler service token added in one commit and removed in the next. It let through a clean push, an accepted value, a branch of commits the remote had, a deletion, and a push to a URL of commits another remote had. It read a linked worktree and a clone that borrows its objects. It gave up on a hung scanner at 10 s, and said *not scanned* for a failing one.

## Options

1. **Do nothing.** A key pushed to a private repo is found by nobody.
2. **Buy GitHub's protection.** At least $50 a month, one repo cannot have it where it is, and by default it would have refused one of the 35. It also lets a push through when it is slow. What it has over a scan on the machine is that it holds for every machine and every push, one made with `--no-verify` included.
3. **Look after the push**, in the precheck or a GitHub workflow. It is simple and has no push to hold up. But every real finding is then a secret to replace, and one on a branch with no pull request is not looked at.
4. **A list of patterns of our own.** No tool to install, and a list always behind the ones others keep.
5. **A scanner run by the pre-push hook** (chosen). It is the last moment a secret is still only here, and the hook already runs in every worktree of an adopted repo. It costs one program to install by hand on each machine. It holds only where the hook runs.

**What was cut from TD-316's scan**, whose rounds did not settle. `secret-scan = "required"` is gone: a hook that `--no-verify` skips cannot promise that every push was scanned, so the setting promised more than it held, and most of the hard cases came from it. `docs/secrets-accept.txt` is gone: a commit is scanned only until the remote has it, so an acceptance is needed for one push, and again only where the commit is rewritten or goes to a second remote. One scan covers all of a push's refs, where there was one for each. In their place is a second look by hand, with no time limit.

## Decision

**GitHub's own protection is not enough for a private repo, and is not worth its price here.** Each machine looks for itself, before the push. Buying it stays open to Paul as a second layer, and no session turns it on.

**Every repo where the hook runs gets the scan alike, public ones too.** The hook cannot know that a repo is public without asking the forge at each push. And in a public repo a password that GitHub does not refuse by default is published at once.

### 1. The script

**`files/scripts/check_secrets.py`**, with its settings beside it in `check_secrets.toml`:

- **By hand:** `check_secrets.py [<revision>…]` scans the commits `git rev-list <revision>…` names (several, and `^<commit>` to leave out, as git takes them), by default those of `HEAD` that `origin/<default>` lacks; `check_secrets.py HEAD` is the whole history. It has no time limit.
- **From the hook:** `check_secrets.py --pre-push <remote>` reads git's ref lines from its input. It drops deletions and scans, once for all refs, the commits `git rev-list <local shas> --not --remotes=<remote>` names: what the remote lacks. Where no ref stands under `refs/remotes/<remote>/` (a new remote, or a URL) it is `--not --remotes`, what no remote has. It has 10 seconds from its start, git's own calls included.

With no commit to scan it runs no scanner and exits 0; by hand it says *nothing scanned: no commit in <revisions>*, never *no secret found*. Otherwise it runs, with every `BETTERLEAKS_*` variable taken out of the environment, since they can change what is found or send it to its provider:

`betterleaks git --redact --no-banner -s --allow-external-objects --include=commit-messages --git-max-blob-mib=2048 --allow-signature=betterleaks:allow -c <settings> --commit-list-file=<file> -o <report>.json .`

`--allow-external-objects` is for a clone that borrows another's objects, which is otherwise not read. `--git-max-blob-mib=2048` is because a file over the tool's own 64 MiB is passed over while the report still says `complete`; one of 76 MB took 1.4 s to read. `--allow-signature` leaves one marker that accepts a line, where the tool also knows `gitleaks:allow`, which no text here names. The scanner's own output is thrown away. The commit list and the report are in a temporary directory that goes with the run.

`check_secrets.toml` is the tool's own rules (`[extend] useDefault = true`) and one more, `doppler-token-other`, for Doppler's other tokens: `\bdp\.(?:ct|st|sa|said|scim|audit)\.(?:[a-z0-9_-]{2,35}\.)?[A-Za-z0-9]{40,44}\b`. The kinds are those of Doppler's own page (docs.doppler.com/reference/auth-token-formats), less `pt`, which the tool's own rules have; the build added `said`.

**What it answers**, the first row that holds:

| | prints | exit |
|---|---|---|
| the report lists a finding that is not accepted, whatever else it says | the refusal below | 3 |
| the scanner exited 0 and the report has `schema_version` `"1"` and `scan.state` `complete`, or it has those two and lists at least one finding, every one accepted | nothing; by hand, *no secret found in N commits* | 0 |
| anything else: the scanner is missing, failed, left no report or one that is not whole, git failed, or the time ran out | *not scanned for secrets*, with the reason and the cure below | 4 |

The scanner's whole process group is ended on every way out: when the time runs out, on a Ctrl-C, and when the script is told to stop. From the hook every line goes to stderr, since a caller may read the push's stdout (`ledger_next_id.py` does).

### 2. The hook

`files/scripts/git-hooks/pre-push` reads git's ref lines once, runs its main-branch guard on them as now, and then hands them to the script. **It refuses the push, with exit 1, only on the script's exit 3.** Every other exit lets the push go. An exit that is none of 0, 3 and 4 has the hook itself print *not scanned for secrets* and the exit code first: a crash of the script, no `python3`, or no script beside a copied hook, for which Python's own exit is 2. The refusal is never exit 2, which the hook's shim reads as *the launcher could not run the pin* and lets through. That case has the shim's own line, *the pre-push hook did not run*, and §7.20 treats it as *not scanned*.

So a scan that is slow, missing or broken never stops work, and never reads as clean (§7.15): the line says so. **What follows it is the second look:**

- **The session** runs the command the line gives, before it opens the pull request, or before it merges where one is open. It names the commits of that push and not the branch checked out, since another branch may have been pushed, and since the remote has them all by then: the pushed commits, less the commit each ref had on the remote and the one `refs/remotes/<remote>/<default>` stood at before the push, the remote being the one pushed to and never another (`check_secrets.py <local sha>… ^<remote sha>… ^<default's sha>`). Each of these that does not exist (a ref new to the remote, a new remote or a URL with no refs here) or is not in this clone is left out, which only scans more, and may name a value in a commit the remote has long had: §7.20 says what to do with one. The script works the command out before it scans; where git fails at that, it names the pushed commits alone. Where the hook itself prints the line, it gives the same command with the pushed commits, less the remote's default as that ref stands here where there is one; with no script beside it, it names those commits, for the pull request to say they were not scanned. If that cannot scan either, it says *not scanned for secrets* in the pull request.
- **The person**, who alone can install the tool, is told by the full attention report (`nudge_user_attention.py`, not the line at a session's start): one line, once for the machine, when `betterleaks` is not on `PATH` and any repo of the roster does not set the scan `off`. That line is easy to miss, so they are also asked once (section 3).

**Not a row of `check_cadence.py`**, which would make the second look without a session's care. It comes after the push as the look by hand does, it would stop a merge each time for a value accepted with `ALLOW_SECRET`, which is stored nowhere, and on a machine with no scanner it could say nothing. It is the next step if *not scanned* turns out to be passed over (*Revisit triggers*).

**Why 10 seconds.** The system's own pushes give up by a clock that counts the hook's time: at 60 seconds in `ledger_next_id.py` and `gate_sweep.py`, and at 20 in ShiftLead's `board.py`, whose whole press has 40. The longest scan above, a whole history, took 3.5. A press with under 10 seconds left can still fail on a hung scanner, and says so, as it does for any slow push.

**`secret-scan = "off"`** in the repo's `docs/cadence.toml` stops the hook's scan and its line, for a repo that does not want it. It is a repo key like `publish-gate` (§9.18.4), whose one value is `off`. The hook reads the main checkout's file, as the shim does for the pin, so a branch cannot turn its own scan off. A file that cannot be read, or any other value, scans. A run by hand scans whatever it says.

### 3. The question, once for a machine

**Where the scan is on and `betterleaks` is not on `PATH`, the person gets one question for the machine, on the board.** A board item and not a ledger entry: it is the person's to answer and there is nothing to build, and the board is what the attention report, the line at a session's start and ShiftLead already bring before them.

**A session files it, told by the line at its start.** The report behind that line (`nudge_user_attention.py --due-only`) looks at the session's own repo and prints one line more when `check_secrets.py --ask` has something to do there, or cannot tell:

- to file, or to close one and file another: *pushes here are not searched for secrets: betterleaks is not installed on this machine. Run `<the script, as this repo runs it> --ask` to ask the person, and carry the board item in your pull request (cadence.md §7.20).*
- to close: *the question about betterleaks on this repo's board is settled. Run `<the same> --ask` to close it, and carry the edit in your pull request (cadence.md §7.20).*
- cannot tell: *not known whether the person was asked about betterleaks on this machine: `<file or board>` cannot be read: <reason>.*

That one place covers a repo just set up, a repo this change reaches by a bump, and a new machine with a clone of either. The adoption checklist's step 1 installs the scanner, or runs `--ask` where the person is not there to.

**The machine remembers what it asked** in `secrets-asked.json`, beside the roster: for each question, the root of the repo's main checkout (never a worktree's), the item's id and the day. One stays listed until it is read as closed, and the newest stays always. A board travels to every machine that has the repo, so it cannot say which of them is without the program, and a question still in a pull request is on no board that another repo's session can read. `--ask` holds a lock on the file while it works, so two sessions at once file one question.

An item is looked up on its repo's board and archive, at `origin/<default>` as last fetched, as the gate sweep reads a board, and then in the main checkout's working tree. Only one in neither is *on no board*, and so is one whose repo is gone from the disk. A record or a board that is there and cannot be read is said, by `--ask` and by the line, and nothing is filed or closed on it (§7.15).

**`check_secrets.py --ask`** works in the checkout it is run in, never in another repo's, and commits nothing. It does the first row that holds, and says what it did or why there was nothing to do:

| | it |
|---|---|
| a listed question is open on this repo's board, and this repo has since set the scan `off`, or `betterleaks` is on `PATH` and the answer is not *Turn the search off*, which a session still has to carry out | closes it |
| `betterleaks` is on `PATH`, or this repo sets the scan `off` | does nothing |
| no question is listed | files one |
| the newest is open on this repo's board, answered *I'll install it* or *Not yet* 30 days ago or more | closes it and files a new one here |
| the newest is open on another repo's board, with any answer given 30 days ago or more | files a new one here, and leaves the old one to that repo's sessions |
| the newest is open on any board otherwise | does nothing: it is before the person, or was answered less than 30 days ago, or a session here has still to turn the search off |
| the newest was closed, and was answered (or, with no answer, closed) 30 days ago or more | files a new one here |
| the newest is on no board, its pull request not merged or never to be, and was filed 30 days ago or more | files a new one here |
| anything else | does nothing |

Where the item to close is not yet in the checkout, whose branch is older than it, `--ask` says so and to merge the default branch first, and writes nothing.

*On `PATH`* is at any version, as for the report's line; one that cannot do the scan is named by the push's own *not scanned* line. Nothing is filed or closed, and no line printed, where the repo has no board or the session runs in the cloud or a container. `ledger_next_id.py`'s `host_line()` holds the test for those two: it is moved out to a function of its own, without the `ledger-ids-host` setting that `host_line()` reads beside it.

**The item** is a `decide`, due in 7 days, its Context `cadence.md §7.20`:

> **Will you install the free program that searches each push for keys and passwords on this computer?**
> - **I'll install it** (default) — you install one program, and a session closes this once it is found
> - **Turn the search off for this repo** — a session turns it off here, and other repos on that computer are asked about in 30 days
> - **Not yet** — nobody does anything, pushes go on unsearched, and you are asked again in 30 days

Its context names the computer by `host-alias`, or says that it has no such name set, never the machine's own name (§9.18.6). It gives the install line, says that until then each push from that computer goes on and says it was not searched, and that the question is asked once for the computer and not for each repo.

**What a session does with the answer**, which the item says too and which needs no ledger entry of its own:

- *Turn the search off for this repo:* write `secret-scan = "off"` with the reason, and close the item, in one pull request.
- *Not yet:* close the item.
- *I'll install it:* leave it. The line at a session's start on that machine says when there is something to close, and `--ask` closes it. A session on another machine cannot tell, and leaves it alone. Where 30 days pass and it is still missing, the person is asked again.

The report's line and a push's *not scanned* stay as they are.

### 4. The two texts

For each finding, its rule, commit, file and line (or *the commit message*) and its id, never the value, and then:

```
pre-push: BLOCKED — a secret is in the commits you are pushing (cadence.md §7.20).
  cure: take it out of the commit that adds it (amend it, or rebase); a later commit that deletes it still pushes it.
  not a secret? end its line with `betterleaks:allow` and why, in the commit that adds it. Where the file takes no comment,
  or that commit must stay: ALLOW_SECRET=<id>[,<id>] git push …, and say so in the pull request.
```

By hand the first line is `check_secrets: a secret is in these commits (cadence.md §7.20).` and the last names the script in place of `git push`. By hand there is one line more, since the commits may be on the forge already: `if it was ever pushed, tell the person, who replaces it at its provider.`

```
pre-push: not scanned for secrets: <reason>. The push goes on.
  cure: <the install line, where the scanner is missing; then> run `<the script, as this repo runs it> <the pushed commits, as section 2 says>` before you open or merge the pull request (cadence.md §7.20).
```

The install line: *install betterleaks 2.0.3 or a later 2.x on your PATH: https://github.com/betterleaks/betterleaks/releases*. The script as this repo runs it is `agent-cadence run check_secrets.py` in a repo with a pin, else its path, as the attention report's settings line does it.

**A finding's id** is the scanner's fingerprint: the SHA-256 of the value, the same in every commit and file. The one rule that goes by a file's name alone (`*.p12` and `*.pfx`, which fires on such a file inside an archive or with text in it) reports no value, no line and no fingerprint: its id is the file's blob id (`git.blob_sha`), or the commit's where there is none. `ALLOW_SECRET` accepts what those ids name for that one run. Anything in it that is not 40 or 64 hex digits is named and accepts nothing. The hash of a weak password can be guessed from, so it goes in no file, commit or pull request.

### 5. The rule: §7.20

*§7.20* stands for the next free number under §7 when the build lands, and every citation of it follows.

> **§7.20** **When a push is refused for a secret, take the secret out of the commits themselves, and tell the person of a real one that was ever pushed.** The pre-push hook searches the commits the remote lacks, with `check_secrets.py`. A later commit that deletes the secret leaves it in the history: amend or rebase the one that added it.
> - **One that was ever pushed is known**, on a private repo too: tell the person, who replaces it at its provider, before anything else. Taking it out of the history does not undo it, so commits the remote had before your push are never rewritten for one without the person. Never write the value or the id the scan gives it in the ledger, the board, a commit or the pull request, nor, in a public repo, where it stands: tell the person that directly, and put an item on the board that names no place and gives the command that shows it: `check_secrets.py HEAD`, or `check_secrets.py origin/<branch>` for one on a branch.
> - **A value that is no secret**, a test's made-up key, is accepted on its line with `betterleaks:allow` and the reason, in the commit that adds it. Where that cannot be, accept it for the one push with `ALLOW_SECRET`, and name its file and the reason in the pull request. Where you cannot tell that it was made up, ask the person before you push. The review reads each acceptance.
> - ***Not scanned for secrets*** is no clean result, nor is *the pre-push hook did not run*. Run the command its line gives before you open the pull request, or before you merge where one is open; where it gives none, run `check_secrets.py` on the commits you pushed. If that cannot scan either, say *not scanned for secrets* in the pull request.
> - **When the line at a session's start says to run `check_secrets.py --ask`**, run it and carry what it wrote on the board in your pull request: it asks the person, once for a machine, about a scanner that is not installed, or closes that question. Do what its answer says, as the item tells you.
> - **It holds only where the hook runs:** not with `--no-verify`, nor in a clone that kept its own hook, a repo that opted out of §4, or a cloud session with no hook installed. There, run it by hand. A repo that must refuse a secret from anywhere needs its forge to do it (§4.12.n).

`builder.md`, *Read the page when*: *a push is refused for a secret, or was not scanned: §7.20*. `reviewer.md`, the same: *the change accepts a value the secret scan found: §7.20*.

### 6. Beside TD-327

TD-327 has the settings script look at the forge's own scanning, and leaves what a forge sells to the repo's owner. This design agrees and changes none of it. The scan here asks no forge, so it works alike for GitHub, GitLab, Bitbucket and a host nothing here knows.

TD-327's rule on where each check belongs, *§4.12.n* here for the number it gets, asks that whichever of the two is built second put the scan there: the secrets row then names §7.20 beside the forge, and *On GitHub nothing looks* becomes *Where the scan of §7.20 runs, it looks before the push; elsewhere, on GitHub nothing looks.* If this build is second, it makes that edit. If it is first, it leaves *(§4.12.n)* out of §7.20's last line and writes in the Log of TD-327's build of the rules (TD-373), or as a comment on PR #402 while that entry is only there, that both are to be added. If TD-327 is not built, neither is needed.

### What it does not do

It does not see a secret typed only while a merge's conflict is resolved (reading merges would refuse a push for what `main` already holds), an annotated tag's message, or, on a push to a remote with no tracking refs here, a commit another remote already has. The tool's own rules pass over binary files (a text file in UTF-16 and a real `.p12` key store among them), images, most lock files, `node_modules` and vendored Go and web code, and the scan keeps that: lock files are full of hashes that look like keys. *No secret found* is said of what it reads. ShiftLead pushes its stage records with `--no-verify`, past the hook; the build files an entry there asking whether they should be scanned. A repo in git's `reftable` format cannot be read by the tool (2.0.3): each push there says *not scanned*. The pushes tools make for themselves (`ledger_next_id.py`, `gate_sweep.py`, ShiftLead's board) are scanned and can be refused, but they show a push's output only when it fails, so *not scanned* on one reaches nobody. What they push is an id or ledger and board text. It reads no old history by itself: the change log asks each repo to run `check_secrets.py HEAD` once. A launcher that must first fetch a new pin takes its own time, before the 10 seconds start.

## The build

One, TD-378. Paul's Go covers it; its own gate is his to lift, and the board item that asks for that shows him the question of section 3.

| Build | Done when |
|---|---|
| **The scan before a push.** `check_secrets.py` and `check_secrets.toml`; the hook's call; the attention report's line; the question (`--ask`, its line at a session's start, `secrets-asked.json` in §9.2's list of the files beside the roster and in this repo's `CLAUDE.md`); `secret-scan` in `cadence_config.py`, the seed and §9.18.4; §7.20, its number in `rule_numbers.txt`, its reason in `cadence-rationale.md`, its lines in `builder.md` and `reviewer.md`; the adoption checklist's step 1 (the scanner is installed beside the launcher, or `--ask` run); the payload lists (`sync.sh`, README); section 6's edit; an entry in ShiftLead's ledger for its `--no-verify` push (*What it does not do*); one `cadence-changes.md` entry: the install line, what a refused or unscanned push asks, and *once for each repo: look for a ledger entry that says its history was searched; with none, run `check_secrets.py HEAD`, file one that says so and at which commit, and nothing of what was found, since a ledger may be public; where a place looks real, put an item on the board in the same commit, which names no place and asks the person to run it, and tell a person who is there of the places directly; rewrite no history*. Tests are offline, with a stand-in scanner on `PATH` that records its arguments, its commit list and its environment, and answers with reports captured from the real one | in a fixture repo: a push with a finding is refused with exit 1, through the shim too, with section 4's text and no value in it, and a clean one passes in silence; the recorded arguments are those above, with no `BETTERLEAKS_*` variable passed on; the commit list is exactly what the remote lacks, for one ref, for two, for a merge of a `main` the remote has, and for a remote with no tracking refs, where it is what no remote has; a deletion and a push of no new commit run no scanner; a scanner that is missing, fails, writes no report, writes one that is not whole or of another version, or hangs, and a script that crashes, each print *not scanned for secrets* on stderr and let the push go, the hung one ended at 10 seconds (the test allows a busy machine 20) with no process of it left, nor after the script is interrupted; a report that is not whole but lists a finding refuses; `ALLOW_SECRET` accepts the value it names, not a second one, and names a malformed one; `off` in the main checkout scans nothing and prints nothing, while on a branch alone, unreadable or of another value it scans; an unscanned push of a branch that is not checked out, and one of the default branch, each print a command that, run after the push, finds the secret planted in it and does not report one planted in a commit the remote had, a push to a second remote that lacks commits `origin` has among them; a `git` that hangs is ended by the same 10 seconds; an exit of 1 with a whole, empty report says *not scanned*; a finding with no value, line or fingerprint (the real report for a `.p12` file inside a zip) refuses, prints its blob id, and is accepted by it; a hook with no script beside it says *not scanned*; the settings file, read, extends the tool's own rules (`useDefault` is true), and its own rule matches a made-up token of each of Doppler's other kinds; by hand the exits are 0, 3 and 4, the default is the branch's own commits, a range with none says *nothing scanned*, and a run past 10 seconds goes on; the attention report has the line when the scanner is missing, not when it is there nor when every repo is `off`, and `--due-only` never has it; `--ask` does what each row of section 3's table says, with a board item in the repo and the record beside a made roster, and a second repo of that roster files nothing while the first one's question is unmerged, open or answered less than 30 days ago; two runs at once file one; an unreadable record, and an unreadable board, are named by `--ask` and by the line, and nothing is filed; an answer to turn the search off that no session has carried out is never closed by `--ask`; a question answered in a repo no session has run in since is asked again from another repo after 30 days; a checkout older than the item to close is told to merge first; a question merged after a newer one was filed is still closed once the program is found; a question filed from a worktree is found after the worktree is gone; the item passes `board_edit.py`'s checks and holds the alias where one is set and never the hostname; `--due-only` has the line to file or to close exactly when `--ask` would, for an unattended session too, in a repo with `ledger-ids-host = "off"` as well, and none in a repo with no board nor in a container; the main-branch guard refuses as before. The pull request shows what the real scanner did with a made-up Doppler token of each kind, a password, a line marked `betterleaks:allow` and a file over 64 MiB |

## Consequences

- Each push takes about 0.3 seconds longer where the scanner is installed, and prints two lines where it is not.
- A person is asked at most once in 30 days for a machine without the scanner, on the board of whichever repo's session came first.
- One more program is installed by hand on each machine, and kept up by hand.
- By the histories above, about one commit in 230 of the private repos would have been stopped, most for a value that is no secret.
- A secret pushed from a machine without the scanner, or past the hook, to a private GitHub repo is still found by nobody.

## Revisit triggers

- Someone Paul does not run machines for pushes to a private repo, or a secret reaches one past the scan: the forge's own protection is then worth its price.
- GitHub makes it free on private repos, or sells it to a personal account.
- betterleaks stops being kept, or its false findings stop pushes more than rarely.
- A sweep finds pull requests merged with *not scanned* unsaid: the second look becomes a row of `check_cadence.py`.
- betterleaks knows Doppler's other tokens: `check_secrets.toml` goes.
