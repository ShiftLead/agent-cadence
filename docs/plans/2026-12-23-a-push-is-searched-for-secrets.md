# Draft for TD-368: each push is scanned for secrets before it leaves the machine

**Status:** a draft to start from, neither approved nor reviewed as it stands. It is what TD-316's first design said of the scan, its context, options and build row included, moved here word for word but for a few joining words when Paul split that design on 2026-12-23. TD-368 says what he asked for, which this draft does not answer yet: private repos first, and whether turning on GitHub's own protection would be enough. Rewrite it from there.
**Date:** 2026-12-23
**Related:** TD-368 (the design this is for); TD-316 (the design it was split from), TD-327 (the forge's own scanning, and turning it on)

What the reviews of TD-316 found about the scan is in `docs/reviews/TD-316.md`: the findings on *what is scanned*, *the scanner's result*, *accepting a value*, *where the hook runs*, *the hook's time limit* and *the refusal's exit code*. The last fix, the 10-second limit (F34, F38), has been read by no design review; the time limit came back in two rounds (F31, F34).

## Context

- **Secrets.** The three public repos have GitHub's secret scanning and push protection on (read through `gh api`, 2026-12-23). Nothing looks at a push from a repo whose forge does not do it, and nothing on this machine looks before the push. The precheck runs after a push, when a secret is already on the forge.
- **Two scanners, tried on 2026-12-23**, each over the whole history of the default branch and over a made repo of eight planted secrets:

  | | gitleaks 8.30.1 | betterleaks 2.0.3 |
  |---|---|---|
  | kept up | *feature complete*, security patches only; its README sends readers to betterleaks | by the same author, last release 2026-12-16 |
  | licence, form | MIT, one binary (22 MB) | MIT, one binary (28 MB) |
  | shiftlead, 6,506 commits | 35.1 s, 13 findings | 3.9 s, 9 findings |
  | this repo, 385 commits | 5.3 s, none | 0.7 s, 3 findings |
  | ledgerboard, 726 commits | 7.8 s, none | 1.2 s, 2 findings |
  | planted, of 8 | 6 | 7 |
  | one commit | not timed | 0.3 s |

  By their files, all 14 betterleaks findings are test fixtures and vendored minified scripts. It can scan a list of commits (`--commit-list-file`), works in a linked worktree, redacts what it prints, checks no key against a provider unless asked, and loads no settings file from the repo it scans. A secret added in one commit and removed in the next is found; one in a commit message is found when asked for (`--include=commit-messages`). `--include=merges` finds one typed into a merge's own resolution, and also reports every line a clean merge of `main` brings in, which the remote already has. Its exit code does not tell a finding from most errors, both 1; its JSON report does, by its findings and its `scan.state`. The eighth planted secret, a Doppler service token (`dp.st.…`), is missed by both, whose rule knows only `dp.pt.`; three lines of settings beside the tool's own rules found it.

## Options

For secrets: **the forge alone** covers no private repo on a free plan, and finds a secret only as it arrives. **The precheck** runs after the push. **A list of patterns of our own** is a second copy of a list others keep, and always behind it. **A scanner run by the pre-push hook** (chosen) is the last moment a secret is still only here, and that hook already runs in every worktree of an adopted repo. betterleaks rather than gitleaks, for the reasons in the table. It is an outside program, as `gh` and `ruff` are; nothing in the payload comes to need it in order to run.

## The scan

**`files/scripts/check_secrets.py`**, run by the shipped `pre-push` hook after its main-branch guard, on the ref lines git gives the hook. For each ref that is not a deletion it takes the commits the remote lacks (`git rev-list <local sha> --not --remotes=<remote>`, the remote being the hook's first argument), and runs one scan for each ref that has any. Where that remote has no tracking refs here (a new remote, or a push to a URL) it leaves out what any remote has (`--not --remotes`), so that published history is not read again:

`betterleaks git --redact --no-banner -s --allow-external-objects --include=commit-messages -c <settings> [--ignore-file <accepted>] --commit-list-file=- -o <report> .`

`<settings>` is `files/scripts/check_secrets.toml`: the tool's own rules (`[extend] useDefault = true`) and one more for Doppler's other tokens, `\bdp\.(?:st|sa|scim|audit|ct)\.(?:[a-z0-9_-]{2,35}\.)?[A-Za-z0-9]{40,44}\b`, which found two made-up ones in the trial; the build checks the token kinds against Doppler's own page. `<accepted>` is `docs/secrets-accept.txt` as the pushed commit holds it (`git show <local sha>:…`), written to a temporary file, so that a line nobody committed accepts nothing and every acceptance reaches the review. With no commit to scan it runs nothing. The scanner's own output is captured and never shown; the script reads the report (a `.json` file) alone. It runs with every `BETTERLEAKS_*` variable removed, since they can change a fingerprint, accept from another file, or send what is found to its provider. `--allow-external-objects` is for a clone that borrows another's objects (`git clone --shared`), which is otherwise not scanned.

| result | the hook |
|---|---|
| the report lists a finding, whatever else it says | exit 1, the push is refused, with the text below |
| exit 0, and the report's `scan.state` is `complete` with no finding | prints nothing; the push goes on |
| anything else: the scanner is missing, failed, left no whole report or one whose `schema_version` is not the string `"1"`, or was not done 10 seconds after the hook began, all refs together | one line, *not scanned*, with the reason, and the install line where it is missing; the push goes on (exit 0), or is refused (exit 1) where the repo sets `secret-scan = "required"` |

The 10 seconds are one limit for the whole push, since the system's own pushes give up by a clock that counts the hook's time: at 60 seconds in `ledger_next_id.py` and `gate_sweep.py`, at 20 in ShiftLead's `board.py`, or less near the end of a press's own 40. A hung scanner is stopped, and the push goes on, before they do, but for a press already near its end, which can still fail and says so. The longest scan of the trial, a whole history, took 3.9. Every refusal is exit 1 and never 2: the hook's shim reads 2 as *the launcher could not run the pin* and lets the push go. A `docs/cadence.toml` that cannot be read, or a `secret-scan` value it does not know, counts as `required` here and is said in the line, since what the repo asked for is unknown.

A failure is never read as clean (§7.15). The scan is a seatbelt, as the main-branch guard is: `git push --no-verify` skips both.

**The setting**, `secret-scan` in the repo's `docs/cadence.toml`, `required` or `off`, unset by default: unset scans where the scanner is installed and warns where it is not. It is a repo key like `publish-gate` (§9.18.4), read from nowhere else. The hook reads the main checkout's file, as the shim does for the pin, so a branch cannot turn its own scan off.

**The install line** names the version tried: *install betterleaks 2.0.3 or a later 2.x on your PATH: https://github.com/betterleaks/betterleaks/releases*.

**The refusal teaches**: for each finding its rule, commit, file and line (or *the commit message*) and its fingerprint, never the value, then:

```
pre-push: BLOCKED — a secret is in the commits you are pushing (cadence.md §7.20).
  cure: take it out of the commit that adds it (amend it, or rebase); a later commit that deletes it still pushes it.
  not a secret? in the commit that adds it (amend or rebase), end its line with `betterleaks:allow` and why. Where that commit must stay, or the file takes no comment, commit its fingerprint to docs/secrets-accept.txt.
```

**§7.20's text**: *A later commit that deletes it leaves it in the history, so amend or rebase the commit that added it. One that was ever pushed is known: tell the person, who replaces it, before anything else. Keep the value itself out of the ledger, the board and the pull request. A value that is no secret, a test's made-up key, is accepted on its line, in the commit that adds it, with `betterleaks:allow` and the reason; or, where that commit must stay or the file takes no comment, by its fingerprint in `docs/secrets-accept.txt`, one to a line, under a `#` line that says why. The review reads each acceptance.*

`docs/secrets-accept.txt` holds a hash of the value and not the value, and is made by hand when first needed.

**What it does not do.** It holds only where the hook runs: a machine with no launcher or one that cannot resolve the pin, a clone whose own `pre-push` hook or `core.hooksPath` was kept, and a repo that opted out of the hook push unscanned, `required` or not. A secret typed only while a merge's conflict is resolved is not seen: `--include=merges` would refuse a push for what `main` already holds. Nor is an annotated tag's message, nor, on a push to a remote with no tracking refs here, a commit that another remote already has, a private one included. It reads no old history: a repo that wants that runs the scanner once by hand. The forge's own scanning, and turning it on, is TD-327's.

The refusal, §7.20 (the next free number when this was written), and its lines in the guides: `builder.md`, *Read the page when*: *a push is refused for a secret: §7.20*; `reviewer.md`, *Read the page when*: *the change accepts a value the secret scan found: §7.20*. The rule opens: **When a push is refused for a secret, take the secret out of the commits themselves, and replace a real one that was ever pushed.**

## The build, as it was planned

| Build | Done when |
|---|---|
| **The scan before a push.** `check_secrets.py` and its settings; the hook's call; `secret-scan` in `cadence_config.py`, the seed and §9.18.4; §7.20, its number in `rule_numbers.txt`, its reason in `cadence-rationale.md` and its lines in `builder.md` and `reviewer.md`; the payload lists (`sync.sh`, README); one `cadence-changes.md` entry with the install line. Tests are offline, with a stand-in scanner on `PATH` that records its arguments, the commit list on its input, the accepted file's text and its environment, and answers as the real one did, captured once | in a fixture repo a push with a finding is refused with the text above and no value in it; a clean one passes in silence; the scanner's recorded arguments are those above, the settings file, borrowed objects and commit messages among them, with no `BETTERLEAKS_*` variable passed on; the commit list is exactly what the remote lacks; an acceptance in the pushed commit accepts and one left uncommitted does not; `off` scans nothing, a branch that sets `off` is still scanned, and an unreadable or unknown setting acts as `required`; a push to a remote with no tracking refs scans only what no remote has; a missing, failing or hung scanner, and a report that is not whole, print *not scanned* and pass, and are refused with exit 1 under `required`, through the shim too; with a hung scanner and two refs the hook returns within its 10 seconds; a deletion and a push with no new commit scan nothing; a linked worktree's push is scanned; a merge of a `main` that holds a finding is pushed; the main-branch guard refuses as before. Its pull request says what the real scanner did with a planted Doppler token |

## Consequences

- Each push takes about a third of a second longer where the scanner is installed, and prints a line where it is not. A repo's first push of a long history takes seconds.
- Each machine installs one more program by hand to be covered.

## Revisit triggers

- betterleaks stops being kept, or its false findings stop pushes more than rarely.
