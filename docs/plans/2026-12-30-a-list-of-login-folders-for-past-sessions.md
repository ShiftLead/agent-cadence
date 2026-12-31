# ADR 2026-12-30: past sessions are looked for in a list of login folders that a launcher writes, beside the folders known today

**Status:** accepted, on Paul's Go of 2026-12-30. Its three rounds ended by the stop rule: build-changing findings of the design reviews were 1, 1, then 0, and a review has read every fix of one. The counted verdict is **Go**, which the judge confirmed. Class: **wide** (it changes what consumers run from the payload, and defines a file another repo writes), cap 6. Reach: **far-reaching** (its build changes `files/docs/cadence.md` and `files/docs/procedures/stranded-work.md`, both in this repo's `[far-reaching]`), so the Go was Paul's to give. Built by TD-512 here, and by an entry asked for in ShiftLead's ledger. This is the past-sessions half of an earlier design, split off by the person's answer of 2026-12-30. Record: `docs/reviews/TD-494.md`; in plain words, `docs/synopses/TD-494.md`.
**Date:** 2026-12-30
**Related:** TD-494 (this design); TD-492 and TD-493 (running sessions: the design and its build, both landed), and `docs/reviews/TD-492.md`, whose rounds 1 to 4 read the earlier draft (sections 2 to 5 of `docs/plans/2026-12-29-one-list-of-tool-homes.md` at commit 804fea9d, pull request #615); PR #613 and TD-491 (`claude_homes()`); TD-301 (`grok-homes`); TD-252, TD-109, TD-102 (the Grok, Gemini and Codex backends); cadence.md §1.13, §9.2, §9.18.6, §9.18.7.

## Context

A coding tool keeps its sessions in a **home**: a folder it finds from a variable, or its default. A second login of the tool is a second home. A **running** session is found from its process, whatever its home (TD-493). A **past** one is found only in a home that `agent_sessions.py` knows:

| tool | the variable, and the default | what is read today for past sessions |
|---|---|---|
| Claude Code | `CLAUDE_CONFIG_DIR`, `~/.claude` | the default, the variable's, and every `~/.claude-*` |
| Gemini CLI | `GEMINI_CLI_HOME`, which names the **parent** of `.gemini`; `~` | `~/.gemini` alone |
| Codex | `CODEX_HOME`, `~/.codex` | one of the two: the variable's where it is set |
| Grok Build | `GROK_HOME`, `~/.grok` | one of the two, each running Grok Build's own, and those in `grok-homes` |

Past sessions are asked for by the session list, by the sweep, which looks in them for work left behind, and by the sweep's row at session start, which does not warn where no session ever ran in a repo. A home that is not known is not reported: its sessions are just absent.

Read on the person's machine on 2026-12-30:

- **On the host**, ShiftLead has seven logins: Claude Code's default, and six in folders of the form it suggests (`~/.claude-<name>`, `~/.gemini-<name>`, `~/.config/grok-<name>`). Claude Code's are all read. Two homes of Gemini CLI, with 186 session files, and two of Grok Build, with 196, are not.
- **In a container** ShiftLead puts every tool's logins in `/shiftlead/profiles/<name>`. The one container here has 880 Claude Code transcripts in four such folders. A script there finds its own session's login through the variable and none of the others. It has a `~/.claude` too, with no transcripts in it.
- **A setting kept by hand is not kept.** `grok-homes` has existed since 2026-12-17 and is not set here.

## Options

1. **Do nothing.** The sessions above stay unseen, and nothing says so.
2. **A name pattern for each tool.** One small change, and nothing for a launcher to do. It misses containers and any folder a person chose, needs a new guess for each tool, and cannot tell *not there* from *none*: with a disk not mounted the pattern matches nothing. A pattern for `/shiftlead/profiles/*` would write one launcher's layout into these scripts.
3. **`grok-homes` made general.** It names any folder, and depends on a person keeping it, which the one we have shows they do not.
4. **Read ShiftLead's own list of logins.** Nothing new to write, but its shape is ShiftLead's to change, and another launcher's would need a second reader (§9.18.7's reason, which stands).
5. **The home of each running process.** It knows a home only while a session runs in it, so the answer for past sessions would change with who is at work.
6. **A small file of our own that a launcher writes.** It is exact, needs no person, works in a container, and can say that a folder is missing. It costs a format to keep, and a launcher that writes it.

Chosen: **6**.

## Decision

**Yes, there is a list, for past sessions.** It is read beside today's homes and never in place of them, so no session found today is lost, but for one kind: those that Codex or Grok Build kept under a *relative* `CODEX_HOME` or `GROK_HOME` (section 2).

**A tool's home**, below, is the folder that holds its files: the variable's folder, and for Gemini CLI the `.gemini` in it. *There*, *missing* and *each once* are said of that folder, links resolved. A tool's **session folder** is the one in its home that holds past sessions: `projects/` for Claude Code, `tmp/` for Gemini CLI, `sessions/` for the other two.

### 1. The file

`tool-homes.json`, beside the machine's `cadence.toml`: in `$AGENT_CADENCE_REG_DIR` where that is set, else `${XDG_CONFIG_HOME:-~/.config}/agent-cadence/`.

```json
{
  "format": 1,
  "written_by": "shiftlead",
  "homes": [
    {"tool": "claude", "folder": "/home/me/.claude-work"},
    {"tool": "gemini", "folder": "/home/me/.gemini-work"}
  ]
}
```

- **`format`**, required, a whole number. It goes up only when an old reader would read the file wrongly. A new field does not raise it, and a reader ignores a field it does not know, since repos pinned at different versions read the one file.
- **`written_by`**, required: the launcher's name, for the messages.
- **`homes`**, required, an array of objects, which may be empty.
- **`tool`**, required, is this repo's word for it: `claude`, `codex`, `gemini` or `grok`.
- **`folder`**, required, is an absolute path with no `~` and no pattern, and is **the value the tool's variable takes**. So Gemini CLI's is the parent, and the reader adds `.gemini`.
- It holds no account, no label and no secret.

**Who writes it.** One launcher, never a person. It writes the whole file to a temporary file in the same directory and renames it into place, so a reader meets the old file or the new one. It makes the directory if it is missing. It writes at its start, when a login is added or forgotten, and when it finds that a home has come or gone, which it looks for from time to time; each time only if the content differs.

**Which logins are in it.** A login's home is `folder`, and for Gemini CLI `folder/.gemini`, never `folder` alone; *there* and *missing* are said of the home.

- A login goes in once its home is there. One that was never signed in may have none, and has no sessions.
- A login in use stays in when its home goes missing, so that a missing listed home means something was there. The launcher needs no record of its own for this: it keeps the entry that the file it wrote last has. If that file is lost, it starts again from the homes that are there.
- A login that was forgotten stays in while its home is there, since a sweep wants its past sessions, and is left out while it is not.

### 2. The homes that are read

One function answers for all four tools: the homes to read for past sessions, each once, where each was named, and why the answer may be short. In order:

1. the default, always. Codex's and Grok Build's is dropped today where the variable is set;
2. the folder the tool's variable names in this process. Gemini CLI's is new. A relative value is not read and is *cannot see*, as Claude Code's is today (Codex's and Grok Build's is read today, from whatever directory the script is in);
3. the file's;
4. what is read today beside these: Claude Code's `~/.claude-*`, `grok-homes`, and each running Grok Build's own home.

Two homes that share one session folder through a link have it read once.

- **The pattern is still read where the file is there.** A login made by hand is in no launcher's list.
- **`grok-homes` stays**, for a home no launcher knows. No such setting is added for the other tools.
- **No running process adds a home for Claude Code, Gemini CLI or Codex**, for option 5's reason. Grok Build's stays, since its register of open sessions is read there.

`claude_homes()` keeps its shape for its callers, a list of paths with `~/.claude` first even where it is not there, and gains the file's homes that are there.

### 3. When past sessions are *cannot see*

As today, only for a tool the repo's `agents` lists, and what was found in other homes stands beside it.

| what is met | the answer |
|---|---|
| there is no file | nothing is said |
| the file cannot be opened, is not JSON, lacks a required top field or has one of the wrong type, or has a higher `format` | *cannot see*, for every tool; none of its entries is read |
| an entry is not an object, or its `tool` is missing or no string | the same; the good entries are still read |
| an entry's `folder` is missing or no absolute path | *cannot see*, for its tool; the others are read |
| an entry's `tool` is not one of ours | skipped, and no fault, since a launcher may know a tool this version does not; `--homes` (section 5) shows it |
| a listed home is missing | *cannot see*, for its tool |
| the home that the variable names in this process is missing | *cannot see*, for its tool, as today for Codex and Grok Build; new for the other two |
| the variable is a relative path (section 2) | *cannot see*, for its tool |
| any other home is missing: a default, a running Grok Build's | nothing, but for the last row; `grok-homes` as today |
| a home is there, and it, its session folder, or a part of that which makes the answer short today, cannot be read | *cannot see*, for its tool |
| a home is there with no session folder | nothing: no session ran there; but for the next two rows |
| `~/.claude` is there with no `projects/` | *cannot see*, as today; but nothing where the file lists another Claude Code home that has one and does not list `~/.claude` |
| no home of Claude Code has a `projects/`, none of Gemini CLI's has a `tmp/`, or no home of the tool is there | *cannot see*, as today |

- The container above is why `~/.claude` has its exception: its logins are elsewhere, and it would say *cannot see* for ever.
- **A fault of the file**, below, is one that hides a Claude Code entry or could: the second and third rows, and the fourth on a `claude` entry.
- **The line names the file, its `written_by` and the folder.** For a higher `format` it says to move the repo's pin, since the file is right and the reader old.
- A listed folder that is an empty mount point reads as empty. Only a missing one is caught.

### 4. Running sessions

They are found from processes. Where there is a `/proc` the list can only add to what is known of one.

- **Claude Code's registers in listed homes** are read, since `claude_homes()` names them. So the session list can mark a listed login's session as running, where today it can say only that one is.
- **A listed home that is missing** is never a reason for a *live* answer: a running Claude Code writes its register in its home, so none runs there. **A fault of the file** is none where there is a `/proc`. With none (macOS), where Claude Code's sessions come from its registers alone, it is *cannot see* for them. A register that is there and cannot be read is *cannot see* for the anchor guard and the session list, as any home's is today.
- **The reaper** gets no *cannot see* from the list. A register in a listed home can only help it: it gives the directory of a Claude Code process that hides its own. Where there is no `/proc` it removes nothing, as today.
- **Grok Build's register of open sessions** is read in just the homes it is read in today (a relative `GROK_HOME`'s too), not in one that only the default or the file adds. A row left by a crash is *cannot see* until someone removes it, and in a home nobody uses it would keep the reaper from its work for good, in a repo whose `agents` lists `grok`. A running Grok Build names its own home.

### 5. Who reads it

| reader | what changes |
|---|---|
| `agent_sessions.py` | sections 2 to 4. The warnings that a tool's format has changed judge, for Gemini CLI, Codex and Grok Build, the newest settled session in all the homes read, and the other files of the home it is in, where today they look in one home; so an old login's old files do not warn for ever. With no such session, they are the files of the home that the variable names, or of the default where it is unset or relative, as today for Codex and Grok Build (but for a relative one; Gemini CLI's is always the default today). Claude Code's registers are judged each by itself, as today |
| `list_sessions.py`, the resume line | for every tool, a session outside the default home names its own (`GEMINI_CLI_HOME=<folder> gemini --resume …`), and one in the default home drops a variable that names another, as Claude Code's does today. It sets that variable and no other. A launcher may set more (ShiftLead sets a `HOME` for Grok Build), which is the launcher's to do |
| `list_sessions.py --homes` (new) | prints the path of `tool-homes.json` and whether it is there, then a line for each home: the tool, its home (for Gemini CLI the `.gemini`), where it was named, and *read*, *empty* or why not. Last, a `cannot see …` line for each reason section 3 gives, one that belongs to no home among them (a file that cannot be read, a relative variable), whatever the repo's `agents` lists. A tool that `agents` leaves out, with no home there and none that the file, a setting or its variable names, gets no such line: it is not installed |
| the sweep's transcript scan (`stranded-work.md`) | takes Claude Code's folders from `--homes`, in place of a list written out in the procedure. Its report carries each `cannot see` line for Claude Code, and each for a fault of the file, so a short scan is never told as a whole one |
| the memory guard | looks for stray notes in the file's Claude Code homes too, since it asks `claude_homes()`. It warns of a fault of the file, since it then looks in fewer folders, and not of a listed home that is missing, which the session list says. Its stand-in for a machine with no Python keeps to today's folders |
| `check_tmp.py` | a temporary directory inside any of these homes is refused, as one inside `~/.claude` is today. It asks for the homes only when it is about to clean a directory, and where the file cannot be read it goes by the others and says so then |
| the anchor guard, the reaper, the sweep row, the memory harvest | no change of their own |

### 6. Containers

The file speaks for the machine it is on, as `~/.config` does, and a container counts as one of its own. A launcher that runs sessions in a container writes a file inside it, with the paths as they are inside, and leaves those logins out of the host's. A script on the host still does not see a container's past sessions, as today.

### 7. The builds

Filed on Paul's Go, both at Low priority, as Paul agreed with it: nothing is lost meanwhile, since the sessions are still on disk.

- **Here, TD-512:** sections 2 to 5 for all four tools at once, and the file's reader. With it go, in `parity-pairs.md`, the format and the row that pairs `claude_homes()` with the memory guard's stand-in, which from then on differ by the file's homes; cadence.md §1.13, §9.2 and §9.18.7, and one new rule for the file, which is the format's home; the sweep's procedure; the rationale of §9.18.7; the list of files beside the roster in `docs/working-on-agent-cadence.md`; `docs/using.md`; and `cadence-changes.md`. Each row of section 3 has a test. Each suite that reaches the function of section 2, the memory guard's and `check_tmp.py`'s among them, unsets the four variables and `XDG_CONFIG_HOME` and sets `AGENT_CADENCE_REG_DIR` to a directory of its own, so that none reads the machine's file.
- **In ShiftLead's ledger, one entry**, asked for on 2026-12-31 with `ao td add --repo shiftlead`, to wait on TD-512: write the file as section 1 says, on the host and in each container it runs, from its logins and its forgotten ones, with its `claude-code` written as `claude`. A test or scratch copy of ShiftLead must not write the machine's file; how it knows itself for one is that entry's to settle. A write that fails is reported and stops nothing.

## Consequences

- With no file, what changes is small: the default home and the variable's are both read for every tool; a relative variable is *cannot see* for Gemini CLI, Codex and Grok Build too; a variable that names a missing home is *cannot see* for Claude Code and Gemini CLI too; a default that is missing, or for Gemini CLI has no `tmp/`, says nothing where another home has one; and the resume line, the format warnings and `check_tmp.py` change as section 5 says.
- Until ShiftLead's half is built, the 196 Grok Build sessions still need `grok-homes`, and the Gemini CLI ones are seen only from a session of their own login.
- One launcher owns the file. Two on one machine would overwrite each other.
- A stale file can outlive its launcher. Where a folder it names is later deleted, past sessions are *cannot see* until the file is deleted, and the line names it.
- A login missing from the file, by a launcher's fault, has its past sessions as unseen as today, and nothing says so. So has a forgotten one whose disk is not mounted.
- A script run with another `HOME`, as in a login whose launcher sets one, looks for the file there, as it does for the roster.
- More homes are read, so the session list takes longer: Codex's store most, since the first line of every session file is read.

## Revisit triggers

- A second launcher that knows logins on the same machine: one file for each writer.
- A person with a second Gemini CLI or Codex home and no launcher: `grok-homes` made general.
- A container's past sessions wanted from the host.
