# Adopt a repo

How a repo starts using agent-cadence: an evaluation first if you want one, the `adopt` command, and a prompt that has
a session do the setup. Install the launcher first ([README](../README.md#install-the-launcher)); once a repo is adopted,
[Using agent-cadence](using.md) says what to run day to day.

## Evaluate first, if you want to

Have a session in the candidate repo read the rules and compare them with how
the repo really works, in both directions:

```text
Let's evaluate https://github.com/ShiftLead/agent-cadence for our use case
here in <this repo>. Read its README and files/docs/cadence.md, compare
against how this repo actually works, and tell me what fits, what needs
adapting, and what doesn't apply. Also look the other direction: are there
lessons we have learned here (conventions, guards, incidents) that
agent-cadence should take? Write those up as findings, or as PRs against
agent-cadence if you can open them. No silent local adaptations. Don't
install anything yet.
```

## Adopt

```bash
git clone https://github.com/ShiftLead/agent-cadence
agent-cadence -C agent-cadence adopt /path/to/your-repo
```

`adopt` runs from the clone's HEAD, which must be clean and on origin's default branch (the pin names a commit
origin has). It reads the target repo's existing ledger and board first and refuses, naming what it found, if they
do not parse. Otherwise it

- creates the *seed* files the repo then owns, where missing: the ledger and board, `docs/claude-memory/MEMORY.md`,
  `docs/cadence.toml`, `AGENTS.md`, `.gemini/settings.json`, `.gitattributes`, `.claude/settings.json` with the
  SessionStart line, and the skill pointers under `.claude/skills/` and `.agents/skills/`;
- appends the `[agent-cadence]` pin to `docs/cadence.toml`;
- measures the code with the recommended lint rules (cadence.md §4.12.13, ruff on `PATH`): with no Python yet, the
  `[lint]` table of the `docs/cadence.toml` it creates is live; with some, the table is there commented out, and the
  counts and the steps to take it are printed. The type checker is not measured then, since it needs the repo's install. A `docs/cadence.toml` you already had is given none;
- installs the git hook shims in the target repo's `.git/hooks` (the main checkout's, shared by its worktrees);
- adds the `.gitignore` lines the cadence needs (the worktree directory, the session index, local settings, `*.code-workspace`);
- sets this clone's memory path for Claude Code (`autoMemoryDirectory` in `.claude/settings.local.json`);
- registers the repo in this machine's *roster*, `~/.config/agent-cadence/repos.txt`, which the attention report
  and cross-repo `Blocked by` references read.

It commits nothing: review the result and land it through a PR like any change. Then finish the
[*Adoption checklist*](../files/docs/cadence.md#adoption-checklist-for-a-new-repo) of cadence.md: the map in `AGENTS.md`, the `precheck`
command in `docs/cadence.toml`, and the forge's merge settings, its own scanning for secrets and vulnerable
packages, and its refusal of a merge with no passing precheck (`agent-cadence run adopt_repo_settings.sh --check`
shows the drift, `--apply` sets what it can).

## Or have a session do the setup

A prompt to paste:

```text
Set up agent-cadence in this repo:

1. If `agent-cadence` is not on PATH, install the launcher (its README,
   "Install the launcher"). Clone https://github.com/ShiftLead/agent-cadence
   (or pull the existing clone) and run `agent-cadence -C <the clone> adopt
   <this repo's root>`. Heed any WARN lines. Then read the rules this repo
   now runs: `agent-cadence path cadence.md`.
2. Do the Adoption checklist's one-time steps that adopt does not:
   - for Claude Code, if .claude/settings.json already existed, add the ONE SessionStart line
     from agent-cadence's files/.claude/settings.json;
   - on each other machine's clone, run adopt again (it changes only what is
     missing, the memory path among it).
3. Fill in the AGENTS.md map that adopt seeded: a Session Hygiene section
   and doc-map rows for the rules, the ledger and the board. Codex reads
   AGENTS.md as is, and adopt's .gemini/settings.json points Gemini CLI at it;
   for Claude Code, make CLAUDE.md the one line `@AGENTS.md`.
4. Set `precheck` in docs/cadence.toml to this repo's whole check as one
   command: the install, then `agent-cadence run lint.py &&` where its [lint] table is live, then the tests. Propose, without applying, the forge settings from cadence.md §4:
   squash-merge only, delete branches on merge, the forge's own scanning on, `cadence/precheck` required to merge, and a 0-approval PR-required
   ruleset if the plan allows one (`agent-cadence run adopt_repo_settings.sh
   --check` shows the drift).
5. Adapt anything cadence.md marks *(adapt per repo)* to this repo's stack,
   in AGENTS.md or docs/cadence.toml, never in the pinned files.
6. If other git repos are nested inside this one, run
   `agent-cadence run hydrate_worktree.sh --detect` and ask me which mode
   each gets in docs/nested-repos.txt (cadence.md, Constellations: nested repos).
7. Verify: `agent-cadence run list_sessions.py` runs; the pre-push shim blocks
   a main push (`echo "r s refs/heads/main s" | .git/hooks/pre-push origin x`
   exits 1); `agent-cadence run check_claude_memory.sh` passes.
8. Commit all of it through a branch and a PR with a review, not to main.
```

