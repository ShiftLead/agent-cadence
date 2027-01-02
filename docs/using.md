# Using agent-cadence

For a repo that is adopted ([Adopt a repo](adopting.md)): the commands of an ordinary day, the launcher's words, the
settings, upgrading, and what each part of the tooling does.

## Day to day

| What | How |
|---|---|
| What does the cadence check say about this PR? | `/cadence` (or `agent-cadence run check_cadence.py --pr N`) |
| Run the merge gate | `agent-cadence run precheck.py --pr N --expect <sha>` |
| What needs me? | `/attention` (or `agent-cadence run nudge_user_attention.py --report`) |
| Has any work been left behind? | `/stranded-work` |
| What can be worked next? | `agent-cadence run ledger.py --pickable` |
| Is someone already on TD-NNN? | `agent-cadence run forge.py in-flight TD-NNN` |
| A new ledger id | `agent-cadence run ledger_next_id.py` |
| Which session holds this checkout? | `agent-cadence run check_anchor.py` |
| Which documents have grown too long, and which references are dead? | `agent-cadence run doc_check.py` |
| Clean up landed worktrees | `agent-cadence run reap_worktrees.sh [--reap]` |
| Carry memories' process rules into your own rules | `/memory-harvest` |
| Move to a newer agent-cadence | `agent-cadence bump [<tag or commit>]` |

## The launcher's words

`agent-cadence` resolves the pin in `docs/cadence.toml` and runs one of these from that commit's tree:

| Word | Does |
|---|---|
| `agent-cadence run <script> [args]` | run a tool from the pinned tree's `scripts/` (`agent-cadence run ledger.py --pickable`) |
| `agent-cadence path [<name>]` | print the pinned tree, or a file in it (`agent-cadence path cadence.md`) |
| `agent-cadence rule [<number>…]` | print one rule of the pinned `cadence.md` by its number (`agent-cadence rule 4.8`), a section's rules (`rule 4`), or every section |
| `agent-cadence lift TD-n --answer <label>` | lift your own `decision (<you>)` gate on an entry, from a session you started and drive; a ShiftLead session that is not yours is refused; if your CLI asks before it runs, `agent-cadence path procedures/lift-allow-rules.md` has an optional allow rule |
| `agent-cadence hook <name>` | what the SessionStart line and the git hook shims call; reads the main checkout's pin |
| `agent-cadence bump [<tag or commit>]` | say how far the pin is behind and name newer tags, or move it (see [Upgrading](#upgrading)) |
| `agent-cadence adopt <repo>` | pin a new repo (see [Adopt a repo](adopting.md)) |
| `agent-cadence gc [--apply]` | list cached trees no repo on this machine pins; `--apply` removes them |

`-C <dir>` works as git's. The pin is a full commit, never a tag or branch, so what a repo runs cannot change
without a PR. The rule is cadence.md §9.19.

## Configuration

- **A repo's settings** live in its `docs/cadence.toml`: the `precheck` command, the review model, the agent
  tools that work it (`agents`), the forge, the worktree root, the thresholds (when an open PR is named at
  session start, when an overdue board item is escalated) and its opt-outs. Every reader goes through
  `cadence_config.py`; `agent-cadence run cadence_config.py` prints each key with its value and source. People
  write the file and tools never rewrite it. The keys are listed in cadence.md §9.18.
- **Your own rules, for all your repos,** live in a *layer*: a markdown file of rules keyed to the § they change
  (`§4.11 override: …`, `§4.8 add: …`), kept in a git repo you own and named under `[[layers]]` in the
  machine's `~/.config/agent-cadence/cadence.toml`. The SessionStart hook prints it. When rules conflict, the
  repo's `AGENTS.md` wins, then the layers (a later one over an earlier), then `cadence.md`. A layer is prose,
  so it cannot replace a shared tool or turn off a gate. `agent-cadence run cadence_layer.py --effective` shows what each rule does;
  `--follow` takes someone else's published layer at a pinned ref.
- **Your other logins' past sessions** are found without a setting where your launcher writes `tool-homes.json` beside that
  file, one line for each login's folder (cadence.md §9.20). `agent-cadence run list_sessions.py --homes` prints every folder
  that is looked in, and why one could not be read. With no such launcher, name a second Claude Code folder `~/.claude-<name>`,
  and list other Grok Build homes in `grok-homes`.

## Upgrading

An agent-cadence upgrade is a PR in your repo. `agent-cadence bump` lists what is newer than the pin; `agent-cadence bump <tag
or commit>` moves the `ref` line to a commit on the source's default branch, refreshes any skill pointer the repo
has not edited, and prints the PR body: the compare and the `cadence-changes.md` entries since the old pin.
Review the compare and merge it like any other change.

## What each part does

Each rule ships with the tool that enforces it, or the check that notices when it is broken.

- **One session per checkout** (cadence.md §1). The first session in a checkout keeps it (the *anchor*); every
  other concurrent session works in a git worktree, so no two sessions share a HEAD, index or working files. A
  SessionStart hook, `check_anchor.py`, finds the live sessions of Claude Code, Codex, Gemini CLI and Grok Build by
  their processes, whatever folder a login keeps its files in, says so when a tool the repo lists in its `agents`
  setting cannot be seen, and warns a second session into a worktree.
  `hydrate_worktree.sh` completes a worktree with what git does not track, `reap_worktrees.sh` removes those
  whose work has landed and in which no process works, and `check_base.py` tells a resumed session when its branch has already merged.
- **A ledger of deferred work** (§2). Anything found and not fixed gets a `TD-NNN` (technical debt) entry, with a *Why* and a
  *Fix*, one file per entry under `docs/ledger/` (an older repo's one-file `docs/technical_debt.md` until
  `ledger.py --split` converts it). `ledger.py --check`
  validates entries and `--pickable` prints what is ready to work, in order; `ledger_next_id.py` takes ids from a
  counter branch on origin so two sessions never take the same number; `forge.py in-flight TD-NNN` says whether
  a PR or branch already has an entry.
- **Never strand work** (§3). Anything that needs the person goes on its ledger entry in a repo whose ledger declares
  `Ledgerboard: 4`, and in any other on a board, `docs/user_attention/` (one file per item), as an
  item with a due date. The SessionStart hook prints what is due; `/attention` is the full report; the
  `/stranded-work` sweep hunts for work left in worktrees, branches, stashes and closed sessions' transcripts.
  Convention changes are announced in an append-only `cadence-changes.md`, which the hook prints once per
  worktree.
- **Branch, PR, review, squash** (§4). A pre-push hook blocks a direct push to the default branch
  (`ALLOW_MAIN_PUSH=1` is the deliberate override). Every PR gets an independent review by another model,
  recorded as a `cadence-review:` comment on the PR. `precheck.py` runs the repo's own test command on the PR's
  head in a clean worktree and records a `cadence/precheck` commit status, so the merge gate spends no CI
  minutes. `/cadence` (`check_cadence.py --pr N`) reads a PR against the §1–§5 rules and prints one row per rule;
  it is a detector, not a gate.
- **Memory in the repo** (§7). A session's memory lives in `docs/claude-memory/` whichever tool it runs in
  (Claude Code writes it through its auto-memory; Codex and Gemini CLI, by hand as `AGENTS.md` tells them),
  git-tracked and reviewed like any other change. A hook warns when memory is left uncommitted or when this
  clone's git hooks are missing (so the main-push block is off), and, for Claude Code, when its auto-memory
  points elsewhere. `/memory-harvest`
  moves process lessons out of memories and into your own rules.
- **The wiring.** One SessionStart line in `.claude/settings.json` (Claude Code), or `agent-cadence hook
  session-start`, which the seeded `AGENTS.md` has Codex and Gemini CLI run first, runs the hook set (memory guard, anchor guard,
  worktree hydration, due items, base check, convention changes, a temp-space check, your layers;
  `cadence_hooks.sh --list` names them), and three git hook shims run `pre-push` (blocks a push to main, and one that adds a key or a password), `post-merge` (names worktrees that can now be
  reaped) and `prepare-commit-msg` (the last adds an agent's `Co-Authored-By:` trailer when `AGENT_NAME` is set). The hook
  line and the shims read the main checkout's pin, so every worktree runs the same version.
