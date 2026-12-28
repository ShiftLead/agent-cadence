# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

agent-cadence is the **canonical source** of a working-cadence system (docs + stdlib-only bash/python scripts + Claude Code skills/hooks) that each consumer repo runs from a **pin**: `[agent-cadence]` in its `docs/cadence.toml` names a commit, and the `agent-cadence` launcher (`launcher/`) runs that tree from a per-machine cache (cadence.md §9.19, TD-129). Nothing is copied into a consumer any more. There is no package and no registry — deliberately (see README "Philosophy / non-goals"; one exception: the package `files/scripts/ledgerboard/`, vendored from a ShiftLead/ledgerboard release by `vendor_ledgerboard.sh`).

**Read the guide for your role in [`files/docs/guides/`](files/docs/guides/README.md) first** (`session.md` if none fits), and a rule's page when the guide says to (`files/scripts/cadence_rule.py 4.8`). [`files/docs/cadence.md`](files/docs/cadence.md) is the system, and its rules (§1 worktrees, §2 the TD ledger, §3 never strand work, §4 review/merge loop, §7 memory and docs) govern how work is done *in this repo* as well — this repo dogfoods itself.

## Commands

```bash
./run_tests.sh                  # full suite as one pass/fail (the precheck runs it with CI=true; a SKIP fails under CI or --strict)
                                #  several files at a time (-j N; --only FILE runs the ones FILE names)
for t in tests/*.sh; do bash "$t"; done   # the same by hand (each file prints its own "N passed, M failed";
                                #  `bash tests/*.sh` runs ONLY the first file — the rest become its $@)
bash tests/test_p2_report.sh    # one suite
./run_tests.sh tests/tools      # by hand, needs basedpyright, and npm with the network: the cases of the type checker and of ESLint on the real tools; the
                                #  suite replays their captured answers (`tests/tools/test_lint_types_real.sh --capture`, `test_lint_eslint_real.sh --capture`
                                #  write them anew when a case or lint.py's call changes, TD-333, TD-334)
files/scripts/lint.py           # lint: the set docs/cadence.toml's [lint] names, plus ruff.toml's extend-select (cadence.md §4.12.13);
                                # `# noqa: … [cadence-baseline: …]` marks an old fault, never written by hand; ruff is the
                                # version docs/lint-baseline.json names. tests/test_lint.sh runs it too, and SKIPs without ruff or basedpyright.
                                # lint.py runs basedpyright too (TD-448; about 30 s), so the precheck needs both on PATH, best at the
                                # versions that file names, which judged the record: with no basedpyright lint.py says *not checked* and the line that installs it, and exits 2.
                                # The old type errors are in docs/lint-types.json, never edited by hand; its settings are in pyrightconfig.json

agent-cadence -C . adopt /path/to/repo   # pin a new repo to this clone's HEAD (seeds, pin, shims, roster; commits nothing)
./sync.sh --pin /path/to/repo          # the migration of a repo still carrying synced copies (TD-129) — by hand, one repo at a time
                                       # sync.sh no longer copies: its copy mode, --verify and sync-all.sh are retired (2026-10-28)

files/scripts/list_sessions.py            # index of local Claude sessions
files/scripts/check_anchor.py             # who holds the anchor checkout
files/scripts/nudge_user_attention.py --report   # machine-wide attention view (the /attention skill)
files/scripts/reap_worktrees.sh [--reap]  # report/remove worktrees whose work has landed
files/scripts/check_cadence.py --pr N     # the cadence check (the /cadence skill): one row per §1–§5 rule, a detector not a gate
files/scripts/cadence_changes.py --list   # convention changes (--hook prints unseen ones once per worktree at SessionStart)
files/scripts/check_secrets.py [<revision>…]  # search commits for keys and passwords (the pre-push hook does it for each push, cadence.md §7.20)
files/scripts/cadence_rule.py 4.8.2       # one rule by its number; after changing a lead, --guides --write copies it into files/docs/guides/ (--guides --check compares)
files/scripts/cadence_hooks.sh --list     # the SessionStart hook set; a new hook is added here, never as a settings.json line
```

**Any ad-hoc run of `agent-cadence adopt` or `sync.sh --pin` against a fixture or a scratch path must set `AGENT_CADENCE_REG_DIR=$(mktemp -d)` first.** Registering the target in this machine's roster (`~/.config/agent-cadence/repos.txt`) is their last mutating step (one writer, `launcher/words.py` `_register`), the file is append-only with no auto-clean, and removing a bad line is manual. The committed test suites already isolate; ad-hoc and review-time runs are the gap — a reviewer polluted the real roster with `/tmp` fixture paths on 2026-08-10. `AGENT_CADENCE_REG_DIR` moves only the roster (every reader and writer honours it, cadence.md §9), so `gh` keeps its credentials; the older `XDG_CONFIG_HOME=$(mktemp -d)` recipe hid them (TD-029, resolved 2026-09-25). `sync-all.sh`, which read its targets from the roster (TD-048), is retired with the copy (TD-129, 2026-10-28), and `consumers.txt` is read by nothing (delete it).

Tests are plain bash: each is self-contained (`run_tests.sh` runs several at once, TD-352), shares no state with another and leaves room for a busy machine where it waits on a clock, overrides `HOME`/`XDG_CONFIG_HOME` (and PATH-shims `gh`) so the real registry, real `~/.claude`, and the network are never touched. A new test's first command, after `set -u`, is `unset $(git rev-parse --local-env-vars)`: a git hook's `GIT_DIR` would send its fixture commits to the caller's repo (TD-409, held by `tests/test_git_env.sh`). Keep new tests fully offline and fixture-driven, and **derive date fixtures from the run date** — hardcoded calendar dates rot the suite (TD-24).

## Layout that matters

- `files/**` — the canonical payload that consumers run from their pin. **All edits to the system happen here.**
- `docs/**` — this repo's *own* live ledger/board/plans (dogfooding). The ledger is at `Ledgerboard: 4`: a question or a step for the person goes on its ledger entry (`ledger.py ask`, `ledger.py step`; cadence.md §3.3), and the board keeps notes alone. Do not confuse `docs/ledger/` (live) with `files/docs/ledger/README.md` (the empty template that seeds consumers, TD-299). Same trap for `user_attention.md`.
- `tests/**`, `ruff.toml`, `sync.sh`, `launcher/` — tooling; nothing here is copied anywhere (`launcher/agent_cadence.py` is installed once per machine by hand). `tests/fixtures/legacy_sync.sh` is the retired copy mode, kept only to make `sync.sh --pin`'s input in a test.
- This clone's hooks are TD-055 shims in `.git/hooks` (`files/scripts/install_git_hooks.sh`, installed 2026-09-27; `core.hooksPath` is unset), so every worktree runs the main checkout's `files/scripts/git-hooks/` — the shipped pre-push main guard runs against its own canonical copy whatever branch a worktree is on.

## The distribution contract

A consumer runs the commit its pin names; an upgrade is an `agent-cadence bump` PR in that repo (cadence.md §9.19). `sync.sh` keeps the payload's three file lists, `SYNC_FILES` / `SEED_FILES` / `RETIRED_FILES`, which `agent-cadence adopt` reads (`launcher/words.py` `_sh_array`):

- **SYNC** — the payload, run from the pinned tree and never present in a consumer. Edit here. `adopt` refuses a repo that still carries a copy; `sync.sh --pin` removes each one still matching its lock hash and keeps an edited one with a WARN.
- **SEED** — created by `adopt` only if missing (ledger, board, `MEMORY.md`, `.claude/settings.json`, …). The consumer owns the content. So a seed, a skill pointer, the pin block and a hook shim name this repo's entries as `agent-cadence#TD-NNN`, never bare, and so does what a script writes into a consumer's pull request, commit or board (cadence.md §2.2; `tests/test_adopt.sh` holds the first, each writer's own test the second; the SessionStart line's `(TD-129)` waits on ShiftLead, TD-381).
- **RETIRED** — once SYNC, dropped from the payload before the pin (TD-057).

**Adding or removing a file from the payload means editing both the array in `sync.sh` and the file-class table in README.md** (`tests/test_readme_sync_table.sh`). Until TD-129's closing slice (2026-10-28) `sync.sh` copied the SYNC files into each consumer and wrote `docs/cadence-sync.lock` (a sha256 per file) for `--verify`; a consumer migrated by `--pin` has no lock and no copies.

Repo-specific behavior stays out of SYNC files. Anything marked *(adapt per repo)* in `cadence.md` gets its concrete form in the consumer's own CLAUDE.md/AGENTS.md or `docs/cadence.toml` — never by editing the payload.

Machine-scope state lives in exactly one machine-local file, `${XDG_CONFIG_HOME:-~/.config}/agent-cadence/repos.txt` (roster of cadence repos on this machine; `remote_repos.txt` optionally filters `/attention remote`, and `secrets-asked.json`, beside them, is `check_secrets.py --ask`'s record of what this machine asked the person, §7.20). Scripts append idempotently under flock; only humans delete lines.

## Conventions this repo enforces on itself

- **Branch → PR → squash merge; never commit to main.** The pre-push hook blocks it; `ALLOW_MAIN_PUSH=1` is the deliberate override. The sanctioned routine uses are a commit touching *only* the `Swept:`/`Swept-deep:` stamp lines of `docs/ledger/README.md` (TD-16; where the forge refuses that push, the same commit goes by a pull request of its own, cadence.md §4.3) — anything else in the commit voids it. The person's own answer on an entry is landed by their tool, one write to a commit, by a pull request of its own or, where the forge accepts it, a direct push (cadence.md §4.5). Every self-authored PR gets an independent cheaper-model review before merge (doc-only PRs get a fact-check against the repo).
- **Merge through step 5's line, run whole as one command** (`files/docs/procedures/cadence.md` step 5, TD-233): `m=$(mktemp -d); python3 files/scripts/check_cadence.py --pr <n> --trailers "$m/gate"; python3 files/scripts/forge.py squash-message <n> --gate "$m/gate" --out "$m" && gh pr merge <n> --squash --match-head-commit "$(cat "$m/sha")" --subject "$(cat "$m/subject")" --body-file "$m/body"; r=$?; rm -rf "$m"; (exit $r)`. The gate hands the merge what it saw, `squash-message` composes the squash with its trailers (`Merged-by:` last), and `--match-head-commit` refuses a push made in between. A bare `gh pr merge <n> --squash` writes no `Merged-by:`. **From a worktree, never add `--delete-branch`**: it merges, then fails on local cleanup, so a merged PR reads as failed. Confirm with `gh pr view <n> --json state`, then `git push origin --delete <branch>` (cadence.md §1).
- **Every deferred problem gets a `TD-NNN` entry** in `docs/ledger/`, one file per entry (Priority/Added/Status/Location/Why/Fix; the Why is the point). Verify a TD's status against the code before working it — status lines lag. A fully resolved entry moves to `docs/ledger/archive/`, which is the richest record of *why* things are shaped the way they are; a partly resolved one stays live with the remainder spelled out in its Status (cadence.md §2).
- **Lifting a person's gate is the person's act** (cadence.md §2.4): an unattended session never runs `agent-cadence lift` or `ledger.py answer`; it only acts on an answer the person has already given, which stands on the entry, and ends it as §3.5.8 says.
- **Parity rules get written down once (§7).** Several behaviors are enforced in two places and must change together — most notably the sweep stamp format/thresholds, split between the `stranded-work` skill (writer) and `nudge_user_attention.py`'s `SWEEP_RE`/`SWEEP_DEEP_RE`/`SWEEP_*_STALE_DAYS`/`sweep_mode()` (reader).
- **Gates judge the index; detectors judge the disk.** A check that blocks something reads `git ls-files`; a check hunting for stranded work walks the filesystem (untracked files are its highest-value target). Mixing them is the trap.
- **A PR that changes a convention adds an entry to `files/docs/cadence-changes.md`** (append-only, ≤3 lines, newest first: what to do, where the rule lives). That file is how sessions in old worktrees and sessions already running learn the change (cadence.md §3); a convention changed without an entry reaches nobody until they reread cadence.md.
- **Decisions live in `docs/plans/` and in the ledger/archive, not in `docs/decisions/`** — this repo has no ADR directory; a plan doc under `docs/plans/` is the ADR and a plan doc that records a decision follows `files/docs/adr-template.md`'s fields (cadence.md §7), and a decision made while working a TD is recorded in that entry (cadence.md §7 routing line). A design's review record (its reviews' models and tokens, and its findings) is `docs/reviews/TD-NNN.md`, named by the design's entry (cadence.md §4.8.17, TD-204).
- **Known dogfooding gaps (2026-09-22 design review, updated 2026-09-25):** the SessionStart hooks run here from `files/scripts/` through this repo's own `.claude/settings.json` — the seed's line with `files/` added, a parity pair `tests/test_cadence_hooks.sh` pins — and memory is git-tracked in `docs/claude-memory/` (TD-038, resolved). The merge gate is the local precheck, not GitHub Actions (TD-148: the account's Actions minutes are one shared pool): `python3 files/scripts/precheck.py --pr <n>` runs `docs/cadence.toml`'s `precheck` (`lint.py`, `CI=true ./run_tests.sh` and the publish gate) on the PR's head in a clean worktree and records the `cadence/precheck` status, which the `ci` row of `/cadence` reads; a PR that changes only `docs/ledger/` or the board gets a shorter command and waits for no suite slot (`[precheck-paths]`, TD-361): `ledger.py --check`, the publish gate and the tests `tests/ledger_readers.txt` lists, so a new test that reads this repo's own ledger or board goes on that list (`tests/test_ledger_readers.sh` catches most that are not; the list's head says which it cannot see, and how to trace); `.github/workflows/ci.yml` runs its job on a PR from a fork (and by hand); on this repo's own PRs the job is skipped (TD-192). An outside PR gets `lint.py` and the suite in GitHub's sandbox. Until TD-207, `/cadence`'s `ci` row puts a ⚠ on every PR here (*runs on every pull_request*), because it does not read a job's `if:`. Read an outside PR's diff and see that run green before running `precheck.py --pr` on it, since the precheck runs the PR's code on this machine. Still run the suite before opening a PR.
- **An unattended team works the ledger here** (`ac-grind`, ShiftLead, on the person's machine): since ShiftLead's home cut over (2026-11-29) the team is defined in the home's `~/.shiftlead/settings.yml` (`teams.ac-grind`: repo, the `build` flow, logins, sessions at once) and each stage's session is briefed by ShiftLead's own flow, so this repo carries no team definition, briefs or techlead primer (`.shiftlead.yml` and `docs/briefs/` were taken out by TD-300; their last text is in git history). A rule a stage's session must follow here goes in this file.
- Scripts are stdlib-only Python 3 and bash by design — a consumer session must be able to read, run, and patch them on the spot. Keep them dependency-free. For the `*.py` files under `files/scripts/` and `launcher/`, and not for the Python inside a shell script, this is held by `tests/test_stdlib_only.sh`; that the oldest Python README.md's Requirements name can parse them, by `tests/test_oldest_python.sh`.
- Only `files/scripts/forge.py` runs GitHub's `gh`; every other script under `files/scripts/` asks it. Held by check 5 of `tests/test_forge.sh`.
