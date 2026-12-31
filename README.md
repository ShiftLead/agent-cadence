# agent-cadence

agent-cadence is a working cadence for repos where AI coding agents do work: a rule set for how concurrent sessions share a
checkout, track what they defer, keep the person informed and get changes merged, plus the hooks, checks and CLI helpers that enforce
or detect each rule. It is for a developer running one or more agent sessions (currently Claude Code, Codex, Gemini CLI, with more
coming) on a repo who has lost work that only existed in a chat, merged a PR nobody reviewed, or found two sessions committing on one
checkout.

The goal is that different agent tools can work the same repo, or a set of repos, side by side, with every piece of work tracked and
nothing lost between sessions. Someone who understands how LLM agents work can then run several at once, hand work from one tool to
another, and step away without losing the thread.

## What you get

Each rule ships with the tool that enforces it, or the check that notices when it is broken.

- **One session per checkout.** The first session keeps the checkout; every other works in a git worktree of its own. A hook at session start
  warns a second session, and helpers complete a new worktree and remove those whose work has landed.
- **A ledger of deferred work.** Anything found and not fixed gets a numbered entry in the repo, with a *Why* and a *Fix*. Tools check
  the entries, hand out the numbers, and say what is ready to work and whether someone is on it already.
- **Never strand work.** What needs the person is written down where the next session start shows it. A periodic sweep hunts for work left in
  worktrees, branches, stashes and closed sessions' transcripts.
- **Branch, PR, review, squash.** A git hook blocks a push to the default branch, and one that adds a key or a password. Every PR gets an
  independent review by another model. The repo's own tests run on the PR's head on your machine, so the merge gate spends no CI minutes.
- **Memory in the repo.** What sessions learn is kept in git, whichever tool they run in, and reviewed like any other change.

[Using agent-cadence](docs/using.md#what-each-part-does) names the tool behind each. The rules are
[`files/docs/cadence.md`](files/docs/cadence.md), numbered so any one can be cited.

## How it runs: pinned, not copied

None of the tooling is copied into your repo, which holds only the files it owns. The repo names a commit of this one in
`docs/cadence.toml`:

```toml
[agent-cadence]
source = "https://github.com/ShiftLead/agent-cadence"
ref = "<a full commit>"
```

The launcher, `agent-cadence`, is one Python file installed once per machine. It makes a read-only tree of that commit under
`~/.cache/agent-cadence/` on first use, and runs the tools from there. The pin is a full commit, never a tag or branch, so what a repo runs
changes only by a PR. Everything in the tree is stdlib-only Python 3 or bash, so an agent session can read, run and patch any of it on
the spot.

## Requirements

- git, bash and Python 3.11 or later (the launcher and the settings reader use `tomllib`).
- `gh` (GitHub) or `glab` (GitLab) for everything that reads PRs: the review check, the precheck status, the
  open-PR line at session start. On Bitbucket, Gitea or Forgejo, which nothing here reads yet, set `forge = "bitbucket"` or
  `"gitea"` (Forgejo's value too): each of those then says that PRs are not checked. A repo with no pull requests at all
  (a bare repo over ssh) sets `forge = "none"`, and the review line goes in the squash commit's body instead.
- Claude Code runs the SessionStart hook and the skills as shipped. Codex and Gemini CLI run the same hook set by
  hand, `agent-cadence hook session-start`, which the seeded `AGENTS.md` asks for first, and read the same
  procedures from `.agents/skills/`.

## Install the launcher

Once per machine, or in a cloud environment's setup script. The line installs release `v0.1.0`; when a newer
tag exists, change the tag in the line:

```bash
d=$(mktemp -d) && git clone -q --depth 1 --branch v0.1.0 https://github.com/ShiftLead/agent-cadence "$d" \
  && mkdir -p ~/.local/bin && install -m 755 "$d/launcher/agent_cadence.py" ~/.local/bin/agent-cadence \
  && rm -rf "$d"   # ~/.local/bin must be on PATH
```

The launcher is the one unpinned piece and its interface is frozen: two launchers on one machine share one cache,
and an older one refuses a tree it cannot run, printing the install line.

## Adopt a repo

```bash
git clone https://github.com/ShiftLead/agent-cadence
agent-cadence -C agent-cadence adopt /path/to/your-repo
```

`adopt` adds the pin, the hooks and the files your repo then owns (ledger, board, memory, settings, `AGENTS.md`), registers the repo on this
machine, and commits nothing: review the result and land it through a PR. [Adopt a repo](docs/adopting.md) has what it does step by step,
what is left to do after it, and two prompts to paste: one has a session evaluate the cadence for your repo first, the other has it do the setup.

## Where to read more

| To | Read |
|---|---|
| adopt a repo, or evaluate it first | [`docs/adopting.md`](docs/adopting.md) |
| run it day to day, set it up your way, upgrade it | [`docs/using.md`](docs/using.md) |
| read the rules | [`files/docs/cadence.md`](files/docs/cadence.md), or the one-page guide for a role in [`files/docs/guides/`](files/docs/guides/README.md) |
| know why a rule is as it is | [`files/docs/cadence-rationale.md`](files/docs/cadence-rationale.md) |
| change agent-cadence itself | [`AGENTS.md`](AGENTS.md), then [`docs/working-on-agent-cadence.md`](docs/working-on-agent-cadence.md) |

## With ShiftLead (optional)

[ShiftLead](https://github.com/ShiftLead/shiftlead), not released yet, is this organization's product: a self-hosted dashboard and CLI that runs
teams of unattended agent sessions, which pick ledger entries and take them to merged PRs. It reads a repo's ledger and board, and this machine's
roster, so a repo needs nothing beyond the cadence to be worked by it. Nothing here depends on ShiftLead.

## Philosophy and non-goals

- **Many tools, one record.** The rules are written for any agent tool, and the record they keep (ledger, board,
  memory, PRs) lives in git, where every tool and every session can read it. No session's chat is the only copy
  of anything.
- **It works alone, and ShiftLead comes first where the two pull apart.** Every rule and tool here runs with no
  ShiftLead installed. Where a choice would serve that better and cost ShiftLead's sessions more, in tokens read
  for one, the choice that serves ShiftLead is taken.
- **A pinned tree, not a package.** Every upgrade is a reviewable diff in the repo's own history, the pin line
  and nothing the repo edited, and the tools stay plain files a session can read. There is one vendored package:
  `files/scripts/ledgerboard/`, the ledger and board formats and the board writer, copied from a tagged
  [ShiftLead/ledgerboard](https://github.com/ShiftLead/ledgerboard) release so every reader parses them the
  same way.
- **The repo carries only what it owns**: its board, ledger, memory, settings and map. A repo shared with people
  who do not use the cadence is not asked to carry anything else.
- **Detectors over gates.** Most checks report and leave the decision to the session; the hard stops are the
  pre-push guard and the precheck, and each has a documented override or carve-out.
- **Not goals:**
  - merging bump PRs automatically: review stays with a person, or a session they direct;
  - a GitHub Actions distribution path: repos may live where an Action cannot reach;
  - any central service: the git remotes, the boards and the ledgers are the only shared state.

## License

MIT; see [LICENSE](LICENSE).
