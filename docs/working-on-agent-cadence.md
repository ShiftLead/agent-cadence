# Working on agent-cadence

What a change to this repo needs that [`AGENTS.md`](../AGENTS.md) has no room for: the payload and its file classes, how the
suite, the lint and the merge gate run here, and how this repo differs from one that only uses the cadence. The rules
of the work are [cadence.md](../files/docs/cadence.md)'s, as in any repo.

## Where things are

- **`files/`** is the payload that other repos run from their pin. Every edit to the system happens here.
- **`docs/`** is this repo's own ledger, board, plans, reviews and memory, and these documents. The live ledger is `docs/ledger/`, at
  `Ledgerboard: 4`: a question or a step for the person goes on its entry, and the board, `docs/user_attention/`, keeps notes alone.
  Both are distinct from the templates under `files/docs/` that `adopt` seeds.
- **`launcher/`, `tests/`, `sync.sh`, `ruff.toml`, `pyrightconfig.json`** are tooling. Nothing in them is copied anywhere, but
  `launcher/agent_cadence.py` is installed once per machine by hand. `tests/fixtures/legacy_sync.sh` is the retired copy mode,
  kept only to make the input of `sync.sh --pin` in a test.
- **This clone's git hooks** are shims in `.git/hooks` (`files/scripts/install_git_hooks.sh`, TD-055; `core.hooksPath` is unset), so every
  worktree runs the main checkout's `files/scripts/git-hooks/`, whatever branch the worktree is on.
- **The SessionStart hooks** run from `files/scripts/` through this repo's own `.claude/settings.json`: the seed's line with `files/`
  added, a parity pair that `tests/test_cadence_hooks.sh` holds. This repo has no pin of itself.

## The payload

A repo runs the commit its pin names, and an upgrade is an `agent-cadence bump` pull request in that repo (cadence.md §9.19).
`sync.sh` keeps the payload's three file lists, `SYNC_FILES`, `SEED_FILES` and `RETIRED_FILES`, which `agent-cadence adopt` reads
(`launcher/words.py` `_sh_array`). `adopt` refuses a repo that still carries a copy of a SYNC file. `sync.sh` no longer copies
anything: its copy mode, `--verify` and `sync-all.sh` were retired on 2026-10-28 (TD-129), and with them the lock file
`docs/cadence-sync.lock`. What is left is `sync.sh --pin <repo>`, the move of one repo off its synced copies, by hand: it removes
each copy that still matches its lock hash and keeps an edited one with a WARN.

**Adding or removing a payload file means editing both the array in `sync.sh` and the table below**
(`tests/test_file_classes.sh` holds them together). Every SYNC file carries a two-line header naming its canonical path here.

**What a consumer owns names this repo's entries as `agent-cadence#TD-NNN`, never bare:** a seed, a skill pointer, the pin block, a
hook shim, and what a script writes into a consumer's pull request, commit or board (cadence.md §2.2). `tests/test_adopt.sh` holds
the first four, and each writer's own test the last. One is left: the SessionStart line's `(TD-129)` waits on ShiftLead (TD-381).

**What only this repo needs stays out of a SYNC file.** Anything cadence.md marks *(adapt per repo)* gets its concrete form in the
consumer's own `AGENTS.md` or `docs/cadence.toml`, never by an edit of the payload.

### File classes

A row names each of its files once, outside brackets; what a file is goes in brackets after it, and a name in there lists nothing
(`tests/test_file_classes.sh`, TD-481).

| Class | Behavior | Files |
|---|---|---|
| SYNC | the payload, run from the pinned tree and never present in the repo — edit here | `docs/cadence.md`, `docs/cadence-rationale.md`, `docs/cadence-incidents.md`, `docs/cadence-changes.md`, `docs/adr-template.md`, `docs/parity-pairs.md` (every format written in one place and read in another, with the test that holds each, §7.9), `docs/guides/README.md`, `docs/guides/builder.md`, `docs/guides/reviewer.md`, `docs/guides/designer.md`, `docs/guides/auditor.md`, `docs/guides/session.md` (a one-page guide for each role, its rule lines copied from `cadence.md` by `cadence_rule.py`, TD-319, TD-320, TD-322), `docs/procedures/stranded-work.md`, `docs/procedures/attention.md`, `docs/procedures/cadence.md`, `docs/procedures/memory-harvest.md` (the procedures any agent follows, TD-093; the memory harvest, TD-125), `docs/procedures/lift-allow-rules.md` (the optional allow rules for the launcher's word *lift*, one per model CLI, which the person adds by hand, TD-342), stranded-work + attention + cadence + memory-harvest skills (each a pointer to its procedure, once under .claude/skills for Claude Code and again under .agents/skills for Codex and Gemini CLI, TD-127), `check_claude_memory.sh`, `check_anchor.py`, `agent_sessions.py`, `session_homes.py` (the folders each coding tool's past sessions are looked for in, a launcher's `tool-homes.json` among them; `agent_sessions.py` imports it, TD-512), `forge.py`, `event_checks.py` (runs each open event gate's check against the forge, read-only: the gate sweep's event runner, TD-219), `hostlog.py` (the host-log check's reader: a gate waiting on an event in the host's own logs, answered from the files the host allows, read-only, TD-230), `gate_sweep.py` (the gate sweep: what ledgerboard's sweep() files, closes and lifts, read from every roster board at origin — a plan, or applied as one PR for a pass's lifts, one sweep PR for this repo's own board and one in each other roster repo whose board it writes, TD-219, TD-229; in a repo at Ledgerboard 4, entries in place of items, and numbers for the entries filed with none, TD-396), `gate_sweep_timer.sh` (the systemd user timer that runs a repo's gate sweep daily, printed or written, never enabled: the person runs systemctl), `nudge_user_attention.py`, `ledger_needs.py` (what waits on the person on a repo's ledger, for the line at session start and the attention report, TD-393), `board_edit.py`, `ledger.py`, `ledger_person.py` (its commands for a repo at Ledgerboard 4: ask the person on an entry, record their answer, close a step, move the board over, TD-394), `person_text.py` and `person_text.json` (text a person reads, checked at its writer: ledgerboard's rules with the process's words, read by `ledger.py`, `board_edit.py` and ShiftLead's msg road, TD-268), `entry_id.py` (the form of a ledger entry's id, the repo's own short name in it, which every other script reads there, TD-358), `ledger_next_id.py` (hands out ledger ids from the counter branch on origin, TD-124), `ledgerboard/__init__.py`, `ledgerboard/board.py` and `ledgerboard/ledger.py` (the package vendored from ShiftLead/ledgerboard since v2.3, TD-213: the ledger and board formats, defined once, the board writer `board_edit.py` wraps, and from v2.4 the package's ledger writer, TD-215), `list_sessions.py`, `session_tail.py` (a past session's last messages and its list of steps, whole, for each tool: what `list_sessions.py --tail` prints, TD-510), `generate_session_index.sh`, `generate_workspace.sh`, `open_worktree.sh`, `hydrate_worktree.sh`, `reap_worktrees.sh`, `adopt_repo_settings.sh`, `check_cadence.py`, `precheck.py` (a repo's own checks on a PR's head, recorded as a commit status, TD-117), `lint.py` (runs the recommended lint set a repo's settings name and says how to cure what fails, TD-330) and its sets, `lint/python-2026-12.toml`, `lint/python-2027-01.toml` (TD-333), `lint/python-2027-02.toml` and `lint/javascript-2027-02.toml` (TD-334), `check_secrets.py` and its settings `check_secrets.toml` (searches the commits a push would send for keys and passwords, with betterleaks: the pre-push hook's call, by hand, and the question on the board for a machine without it, TD-378), `doc_check.py` (the documents that have grown too long, what nothing refers to, and the dead references, TD-478), `suite_worker.py` (a suite on another of the person's machines, TD-401), `suite_slot.py` (at most N full suites at a time on one machine: the slot `precheck.py` takes around its command, TD-305), `check_base.py`, `check_tmp.py` (warns at session start before the filesystem of /tmp, or of the session's own temp directory, runs out of inodes or space, TD-154, TD-423), `cadence_changes.py`, `cadence_config.py`, `cadence_layer.py` (prints the person's own cadence layers at session start, TD-126, and follows someone else's at a checked pin, TD-130), `cadence_rule.py` (prints one rule of `cadence.md` by its number, a section's rules, or every section: the launcher's word *rule*, TD-318), `lift.py` (the person's lift of their decision gate, refused from any session they did not start and drive: the launcher's word *lift*, TD-340), `memory_harvest.py` (the memory harvest's read-only inventory of every roster repo's memories, and the record of what was judged, TD-125), `review_stats.py` (design-review outcomes rebuilt on demand from every roster repo's review records and Escaped from fields, TD-204), `cadence_hooks.sh`, `install_git_hooks.sh`, `git-hooks/pre-push`, `git-hooks/post-merge`, `git-hooks/prepare-commit-msg` |
| SEED | created by `adopt` if missing, never overwritten — the repo owns the content | `ledger/README.md` (a split ledger's preamble, ledgerboard v2: one file per entry from the first, never beside an older repo's one-file ledger, which ledger.py's split converts, TD-299), `user_attention.md` + `user_attention/README.md` (a v3 board, ledgerboard v3.0: the fixed stub and its directory's preamble, seeded together or not at all, TD-263, and not in a repo that asks its person on its ledger and keeps no board, TD-440), `claude-memory/MEMORY.md`, `.claude/settings.json`, `cadence.toml` (the repo's settings, TD-096), `AGENTS.md` (the map any agent tool reads, with the cadence's wake-up first, TD-092), `.gemini/settings.json` (makes Gemini CLI read `AGENTS.md`, TD-111), `.gitattributes` (text is LF, cadence.md §7.14, TD-187) |
| RETIRED | once SYNC, now dropped from the payload | `ledgerboard.py` (the single module, become the package with ledgerboard v2.3, TD-213) |

## Tests

`./run_tests.sh` runs the suite as one pass or fail, several files at a time (`-j N`; `--only FILE` runs the ones FILE names). A SKIP
fails under `CI=true` or `--strict`. One suite alone is `bash tests/test_p2_report.sh`; `bash tests/*.sh` runs only the first file, since
the rest become its arguments.

A file that fails while the day changes, by UTC or by the local clock, is run again once, and its line says *run again*: it read the date
before midnight and the scripts it calls read it after (TD-530). The second run's result counts, and what failed in the first is
printed under that line. A failure within one day is never run again.

A test is plain bash and self-contained: `run_tests.sh` runs several at once (TD-352), so it shares no state with another and leaves room
for a busy machine where it waits on a clock. It overrides `HOME` and `XDG_CONFIG_HOME` and puts a stand-in `gh` on `PATH`, so the real
roster, the real `~/.claude` and the network are never touched. A new one:

- is fully offline and driven by fixtures;
- has as its first command, after `set -u`, `unset $(git rev-parse --local-env-vars)`: a git hook's `GIT_DIR` would send its fixture commits
  to the caller's repo (TD-409, held by `tests/test_git_env.sh`);
- derives its date fixtures from the run date, since a date written out rots the suite (TD-24);
- goes on `tests/ledger_readers.txt` if it reads this repo's own ledger or board (see *The merge gate* below).

`./run_tests.sh tests/tools` is run by hand and needs basedpyright, and npm with the network: the cases of the type checker and of ESLint on the
real tools. The suite replays their captured answers; `tests/tools/test_lint_types_real.sh --capture` and `test_lint_eslint_real.sh --capture`
write them anew when a case or `lint.py`'s call changes (TD-333, TD-334).

## Lint and types

`files/scripts/lint.py` runs the set that `[lint]` in `docs/cadence.toml` names, plus `ruff.toml`'s `extend-select` (cadence.md §4.12.13), and
basedpyright (TD-448), which takes about 30 seconds. `tests/test_lint.sh` runs it too, and SKIPs without ruff or basedpyright.

- Both tools must be on `PATH`, best at the versions `docs/lint-baseline.json` names, which judged the record. With no basedpyright `lint.py` says
  *not checked* and the line that installs it, and exits 2.
- An old fault is marked on its line, `# noqa: … [cadence-baseline: …]`, and never by hand. No old type error is left, so there is no
  `docs/lint-types.json` to record them (TD-533). The type checker's settings are in `pyrightconfig.json`.

## Documents

`files/scripts/doc_check.py` lists the documents past their limit (cadence.md §7.22). It checks links with rumdl, which must be on `PATH`, at the
version `.github/workflows/ci.yml` installs: `tests/test_doc_check.sh` runs the real one and SKIPs without it.

## The merge gate

The gate is the local precheck, not GitHub Actions, whose minutes are one pool for the whole account (TD-148):

- **`python3 files/scripts/precheck.py --pr <n>`** runs `precheck` from `docs/cadence.toml` (`lint.py`, `CI=true ./run_tests.sh` and the publish
  gate) on the pull request's head in a clean worktree, and records the `cadence/precheck` status that the `ci` row of `/cadence` reads.
- **A pull request that changes only `docs/ledger/` or the board** gets a shorter command and waits for no suite slot (`[precheck-paths]`, TD-361):
  `ledger.py --check`, the publish gate and the tests that `tests/ledger_readers.txt` lists. `tests/test_ledger_readers.sh` catches most tests that
  should be on that list and are not; the list's head says which it cannot see, and how to trace them.
- **`.github/workflows/ci.yml`** gives a pull request from a fork `lint.py` and the suite in GitHub's sandbox, and runs by hand; on this repo's own
  pull requests its job is skipped (TD-192). Until TD-207, the `ci` row puts a ⚠ on every pull request here (*runs on every pull_request*),
  because it does not read a job's `if:`.
- **An outside pull request:** read its diff and see that workflow green before you run `precheck.py --pr` on it, since the precheck runs its code
  on this machine. For a fork's it refuses without `--fork-ok`, which is the person's to give (cadence.md §4.12.3).

## Trying `adopt` or `sync.sh --pin` by hand

Set `AGENT_CADENCE_REG_DIR=$(mktemp -d)` first, whenever the target is a fixture or a scratch path. The last thing either does is register the
target in this machine's roster, `~/.config/agent-cadence/repos.txt` (one writer, `launcher/words.py` `_register`). The file is append-only with
no automatic clean-up, and only a person deletes a line. A review once put `/tmp` fixture paths on the real roster (2026-08-10). The
variable moves only the roster, and every reader and writer honours it (cadence.md §9), so `gh` keeps its credentials; the older way, a temporary
`XDG_CONFIG_HOME`, hid them (TD-029).

Also beside the roster: `remote_repos.txt`, an optional filter for `/attention remote`; `secrets-asked.json`,
where `check_secrets.py --ask` records what this machine asked the person (cadence.md §7.20); and `tool-homes.json`, where a launcher lists every
login's folder, so that past sessions are found there (cadence.md §9.20, TD-512). A suite that reaches its reader, `session_homes.py`, unsets
`CLAUDE_CONFIG_DIR`, `CODEX_HOME`, `GEMINI_CLI_HOME`, `GROK_HOME` and `XDG_CONFIG_HOME`, or sets its own, and sets `AGENT_CADENCE_REG_DIR` to a
directory of its own, so that it reads no real login. `consumers.txt` is read by nothing: delete it.

## Where a decision is written

- **A decision** is a plan in [`docs/plans/`](plans/README.md), in the fields of `files/docs/adr-template.md`, or, made while working an entry, that entry. This repo has no
  `docs/decisions/` (cadence.md §7.3).
- **A design's review record** (its reviews' models and tokens, and its findings) is `docs/reviews/TD-NNN.md`, named by the design's entry
  (cadence.md §4.8.17, TD-204).
- **`docs/ledger/archive/`** is the richest record of why things are shaped as they are.
- **Memory** is git-tracked in `docs/claude-memory/` (TD-038).

## The unattended team

A ShiftLead team, `ac-grind`, works this ledger on the person's machine. Since 2026-11-29 it is defined in ShiftLead's home there
(`~/.shiftlead/settings.yml`, `teams.ac-grind`: repo, the `build` flow, logins, sessions at once), and ShiftLead's own flow briefs each
stage's session. So this repo carries no team definition, briefs or techlead primer: `.shiftlead.yml` and `docs/briefs/` were taken out by TD-300, and their last
text is in git history. A rule that a stage's session must follow here goes in `AGENTS.md`.
