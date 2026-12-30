# ADR 2026-12-29: a live session's folder is read from its process, and past sessions' folders from one list that a launcher writes

**Status:** proposed. Four rounds ended on a counted **Hold: split or narrow**, which the judge confirmed: build-changing findings of the design reviews were 7, 3, 1, 1, and three rounds reopened an earlier one, mostly on how live sessions are found (section 1). F63 and F70 are fixed and no design review has read the fixes. Class: **wide** (it changes what consumers run from the payload, and defines a file another repo writes), cap 6. Reach: **far-reaching** (its builds change `files/docs/cadence.md` and `files/docs/procedures/stranded-work.md`, both in this repo's `[far-reaching]`), so the Go is the person's. Record: `docs/reviews/TD-492.md`; in plain words, `docs/synopses/TD-492.md`.
**Date:** 2026-12-29
**Related:** TD-492 (this design); PR #613 (`claude_homes()`, open when this was written, and what this builds on) and TD-491, which it files; TD-301 (`grok-homes`); TD-252 and TD-278, TD-109, TD-102 (the Grok, Gemini and Codex backends); cadence.md §1.13, §1.14, §9.2, §9.10, §9.18.6, §9.18.7. Builds: TD-493, TD-494; ShiftLead's half is an entry in its own ledger.

## Context

A coding tool keeps its sessions in a **home**: a folder it finds from a variable, or its default. A second login of the tool is a second home. `agent_sessions.py` finds homes in a way of its own for each tool:

| tool | the variable, and the default | what is read today |
|---|---|---|
| Claude Code | `CLAUDE_CONFIG_DIR`, `~/.claude` | `~/.claude`; with #613 also the variable's folder and every `~/.claude-*` |
| Gemini CLI | `GEMINI_CLI_HOME`, which names the **parent** of `.gemini`; `~` | `~/.gemini` alone |
| Codex | `CODEX_HOME`, `~/.codex` | one of the two: the variable's where it is set |
| Grok Build | `GROK_HOME`, `~/.grok` | one of the two, each running process's own home, and those in `grok-homes` |

What was read on the person's machine on 2026-12-29:

- **On the host, a name pattern for each tool would do today.** ShiftLead has seven logins there: one is Claude Code's default, and six are in folders of the form it suggests, `~/.claude-<name>`, `~/.gemini-<name>` or `~/.config/grok-<name>`. A person may give any other folder.
- **In a container none of those patterns does.** ShiftLead puts a container's logins in `/shiftlead/profiles/<name>`, for every tool alike. The one container here has 822 Claude Code transcripts in four such folders, and its repo runs these scripts. With #613, a script run there from a session finds that session's own login through `CLAUDE_CONFIG_DIR` and misses the other three; run from a plain shell it misses all four. So the reaper, run in one login's session, does not see a live session of another. A pattern for `/shiftlead/profiles/*` would write one launcher's layout into these scripts.
- **A list kept by hand is not kept.** `grok-homes` has existed since 2026-12-17 and is not set on this machine, so 189 past Grok sessions in two homes are unseen. Another 180 of Gemini CLI's are, in two homes no setting can name.
- **A pattern cannot tell *not there* from *none*.** If a login's folder is on a disk that is not mounted, the pattern matches nothing and the answer reads as complete.

## Options

1. **Do nothing.** #613 covers Claude Code on a host. Containers, Gemini CLI and Codex stay unseen.
2. **Read the home of each running process**, for live sessions. Linux shows a process's variables in `/proc/<pid>/environ`, and Grok Build's homes are found so today. It needs no file, no launcher and no naming, and covers the case that does harm: a worktree removed under a live session. It says nothing of past sessions.
3. **A pattern for each tool**, for past ones. One small change and nothing for a launcher to do. It misses containers and any folder the person chose, takes in a copy of a home kept beside it, and needs a new guess for each tool.
4. **A setting in the machine's `cadence.toml` for every tool**, `grok-homes` made general. It names any folder, and depends on a person keeping it, which the one we have shows they do not.
5. **Read ShiftLead's own list.** Nothing new to write, but its shape is ShiftLead's to change, and another launcher's would be a second reader (§9.18.7's reason, which stands).
6. **A file of our own that a launcher writes**, for past ones. It is exact, needs no person, works in a container, and can say that a folder is missing. It costs a format to keep, and a launcher that writes it.

Chosen: **2 for live sessions and 6 for past ones.** Option 2 alone is worth having if the list is turned down.

## Decision

Proposed: **yes, there is a list, and it is for past sessions.** For live sessions it can only add one: nothing wrong with it hides a session that the processes show, or makes the answer *cannot see*, which would keep the reaper from its work. It is read beside today's defaults, pattern and setting and never in place of them, so no session found without the file is lost with it. With no file, what changes for Gemini CLI, Codex and Grok Build is that the default and the variable's home are both read, that a relative variable is *cannot see* for past sessions, and that a missing default says nothing where another home is there. A missing home that the variable names becomes *cannot see* for Gemini CLI and Claude Code too.

**A tool's home**, below, is the folder that holds its files: the variable's folder, and for Gemini CLI the `.gemini` in it. *There*, *missing* and *each once* are always said of that folder, links resolved.

### 1. Live sessions

- **Claude Code** gains the homes that running processes name: the `CLAUDE_CONFIG_DIR` in the environment of every process of this user that has one, a relative one taken from the process's working directory, as Grok Build's is today; and for a Claude Code process that has none, the `.claude` in its `HOME`. A Claude Code process here is one whose `/proc/<pid>/comm` is `claude`, or whose executable's path holds `/claude/versions/`, since one started by that path is named by its version. They join `claude_homes()` (section 3), so past sessions gain them too. A process that carries the variable is not asked what it is: a shell or a server that inherited the variable names a home that is harmless to read, and a session is still told by its register.
  - A home that is not there is passed over. A container's process, seen from the host, is this case: its path is one inside the container.
  - A Claude Code process whose environment cannot be read makes Claude Code's live sessions *cannot see*, and the line gives its pid. One that has ended, a zombie among them, is passed over, and so is any other process that cannot be read.
- **Claude Code's registers in listed homes** (section 2) are read too. They add nothing where processes can be read, and are read because `claude_homes()` holds them. A register that cannot be read, in a home known from the list alone, is passed over, since a session running there names the home itself, which makes it known from a process too, and then it is *cannot see*. So nothing about the list makes the live answer *cannot see*.
- **Gemini CLI, Codex and Grok Build** are looked for in `/proc` always, whatever homes are there. Today `live()` does not look where the tool's one checked home, the variable's or else the default, cannot be listed, and says so only if the repo's `agents` lists the tool, so a running session can read as nobody. The homes now decide only whether *cannot see* is said beside what was found: it is, for a tool that `agents` lists, where none of its homes is there and can be listed, as today.
- **Grok Build's register of open sessions** is read in just the homes it is read in today: the variable's, or `~/.grok` where that is unset; those in `grok-homes`; and running processes'. It is not read in a home that only section 3 adds. A row left by a crash is *cannot see* until someone removes it, and a home nobody uses would keep the reaper from its work for good. A running Grok Build names its own home.
- **A relative variable** in this script's own environment is no fault for live sessions, where #613 makes it one for Claude Code: the processes that carry it are read from their own directories. Where there is no `/proc` it stays *cannot see* for Claude Code, as in #613.
- **A test must not find the machine's real sessions**, which is why #613 left processes out. So each suite that asks about sessions sets `CADENCE_TEST_PROCESSES_UNDER=<its temporary directory>`. With it, a Claude Code home named by a process counts only inside that directory, a process of the other three only where its working directory is inside it, and a process that cannot be read is passed over. While it is set, every live answer carries a *cannot see* line that names it unless `HOME` is inside that directory too, so that it cannot leak into real use unseen.
  - That an unreadable Claude Code process is *cannot see* is tested without the switch, by standing in for the function that reads every process's environment, as the tests already stand in for `procfs_available()`; so no real one is read.
- **A `~/.claude` with no `sessions/`** is *cannot see* for live sessions, as in #613, in a container too. The line names the folder, and making it is the cure.
- **The reaper's warning** prints why it could not see. Today it says only that the register could not be read.

### 2. The file

`tool-homes.json`, beside the machine's `cadence.toml`: in `$AGENT_CADENCE_REG_DIR` where that is set, else `${XDG_CONFIG_HOME:-~/.config}/agent-cadence/`.

```json
{
  "format": 1,
  "written_by": "shiftlead",
  "homes": [
    {"tool": "claude", "folder": "/home/me/.claude-work"},
    {"tool": "gemini", "folder": "/home/me/.gemini-work"},
    {"tool": "grok", "folder": "/home/me/.config/grok-old", "forgotten": true}
  ]
}
```

- **`format`**, required, a whole number. It goes up only when an old reader would read the file wrongly. A new field does not raise it, and a reader ignores a field it does not know, since repos pinned at different versions read the one file.
- **`written_by`**, required: the launcher's name, for the messages.
- **`homes`**, required, an array of objects, which may be empty.
- **`tool`**, required, is this repo's word for it: `claude`, `codex`, `gemini` or `grok` (`BACKENDS`).
- **`folder`**, required, is an absolute path with no `~` and no pattern, and is **the value the tool's home variable takes**. So Gemini CLI's is the parent, and the reader adds `.gemini`.
- **`forgotten`**: `true` marks a login that was forgotten. Anything else is as if absent. Where two entries name one home, it is forgotten only if both say so.
- It holds no account, no label and no secret.

**Who writes it.** One launcher, never a person. It writes the whole file to a temporary file in the same directory and renames it into place, so a reader meets the old file or the new one. It makes the directory if it is missing. It writes at its start, when a login is added or forgotten, and when it finds that a login's home has come to be there, which it looks for from time to time; each time only if the content differs.

**A login is listed once its home is there, and is not taken off because the home has gone.** For Gemini CLI that is the `.gemini` in `folder`, not `folder` itself. So a listed home that is missing was there once. A login that was set up and never signed in may have no folder, and has no sessions. The launcher needs no record of its own for this: an entry in the file it wrote last is kept while it still knows the login, as its own or as forgotten. If that file is lost, as when a container is rebuilt, it starts again from the homes that are there.

**A forgotten login stays, marked.** Its folder is read as any other, since a sweep wants its past sessions. A login added back loses the mark. The mark counts for nothing on the tool's default home, or on the one this process's variable names.

### 3. Past sessions

One function answers for all four tools: the homes to read, each once, where each was named, and why the answer may be short. In order:

1. the default, always. Today Codex's is read only where the variable is unset, and so is Grok Build's unless a running process or `grok-homes` names it;
2. the folder the tool's variable names in this process. Gemini CLI's is new. A relative value is not read and is *cannot see*, as #613 has it (Codex's and Grok Build's is read today, from whatever directory the script is in);
3. the running processes' homes, for Claude Code (section 1) and Grok Build;
4. the file's;
5. Claude Code's `~/.claude-*`, and Grok Build's `grok-homes`.

#613's `claude_homes()` stays as it is to its callers, a list of paths with `~/.claude` first even where it is not there, and takes its paths from this function, so whatever asks it is given the file's homes too.

- **The pattern is still read where the file is there.** A login made by hand is in no launcher's list. The price is what #613 accepted: a copy of a home kept under such a name is read as a home, and §1.14 says to name a copy otherwise.
- **`grok-homes` stays**, for a home no launcher knows. No such setting is added for the other tools: a home made by hand is seen from a session that runs in it, and Claude Code has the pattern.

**When past sessions are *cannot see*.** As today, only for a tool the repo's `agents` lists, and what was found in other homes always stands beside it.

| what is met | the answer |
|---|---|
| there is no file | nothing is said |
| the file cannot be opened, is not JSON, lacks a required field or has one of the wrong type, or has a higher `format` | *cannot see*, for every tool; none of its entries is read |
| an entry is not an object, or its `tool` is missing or no string | the same; the good entries are still read |
| an entry's `folder` is missing or no absolute path | *cannot see*, for its tool; the others are read |
| an entry's `tool` is not one of ours | skipped, and no fault, since a launcher may know a tool this version does not; `--homes` shows it as *no backend*, which is how a misspelled name is found |
| a listed home is missing | *cannot see*, for its tool; if `forgotten`, nothing |
| a home is there, and it or its session folder (`projects/`, `tmp/`, `sessions/`), or a folder or file in that which today makes the answer short, cannot be read | *cannot see*, for its tool, whatever the other homes give |
| a home is there and holds no sessions yet | nothing: it is empty, but for the two rows below |
| `~/.claude` is there with no `projects/` | *cannot see*, as in #613; but nothing where the file lists another Claude Code home that has one and does not list `~/.claude` |
| no home of Claude Code has a `projects/`, or none of Gemini CLI's a `tmp/` | *cannot see*, as today |
| no home of the tool is there | *cannot see*, as today |
| the home that the tool's variable names in this process is missing | *cannot see*, for its tool, as today for Codex and Grok Build; it is new for the other two |
| any other home is missing: a default, a process's | nothing; `grok-homes` as today |

- The container above is why `~/.claude` has its exception: ShiftLead's logins are elsewhere there, and it would say *cannot see* for ever. Where the file does list `~/.claude`, an empty one is a fault.
- **The line names the file, its `written_by` and the folder.** For a higher `format` it says to move the repo's pin, since the file is right and the reader old.
- **A listed folder that is an empty mount point** reads as empty. Only a missing one is caught.

### 4. Containers

The file speaks for the machine it is on, as `~/.config` does (§9.10 says never to share it), and a container counts as one of its own. A launcher that runs sessions in a container writes a file inside it, with the paths as they are inside. The host's file leaves those logins out. So a script on the host still does not see a container's sessions, as today, and one inside the container now does.

### 5. Who reads it

| reader | what changes |
|---|---|
| `agent_sessions.py` | sections 1 and 3; the warnings that a tool's format has changed look in every home but one marked forgotten, whose files as a rule never change again, where today they look in one (with #613, in each of Claude Code's) |
| `list_sessions.py`, the resume line | for every tool, a session outside the default home names its own, `GEMINI_CLI_HOME=<folder> gemini --resume …`, and one in the default home drops a variable that names another, as #613 does for Claude Code. It sets the home's variable and no other. A launcher may set more (ShiftLead sets `ANTHROPIC_CONFIG_DIR`, and a `HOME` for Grok Build), which is the launcher's to do |
| `list_sessions.py --homes` (new) | prints the path of `tool-homes.json` and whether it is there, then a line for each home, for a person or an agent to read: the tool, the folder, where it was named, and *read*, *empty* or why not |
| the sweep's transcript scan (`stranded-work.md`) | takes the folders from `--homes` in place of a list written out in the procedure |
| the memory guard and the harvest | nothing here. TD-491 has the guard look for stray notes in every home `claude_homes()` names, which then takes in the file's. Which login's settings the guard and the harvest read is TD-491's own matter, and no list changes it |
| `check_tmp.py` | a temporary directory inside any of these homes is refused, as one inside `~/.claude` is. Where the list cannot be read it goes by the others and says so |
| the anchor guard, the reaper, the sweep row | nothing but the reaper's reason: they ask `agent_sessions.py` |

### 6. The builds

- **TD-493, live sessions**: section 1 but for listed homes, with Claude Code's running processes in `claude_homes()`, and the test switch, with the rule it changes (§1.13), the rationale and `cadence-changes.md`. After #613. It needs no file, and stands if the list is turned down.
- **TD-494, the list**, after TD-493: the file's reader, the rest of sections 1, 3 and 5 for all four tools at once, the format in `parity-pairs.md`, the rules (§1.13, §9.2, §9.18.7 and one new rule for the file), the sweep's procedure, the rationale, `docs/working-on-agent-cadence.md`'s list of files beside the roster, `docs/using.md`, and `cadence-changes.md`. Its tests, and each suite that asks about sessions, unset the four variables and `XDG_CONFIG_HOME` and set `AGENT_CADENCE_REG_DIR` to a directory of their own, so that no test reads the machine's file.
- **ShiftLead's half**, after TD-494, in its own ledger: write the file as section 2 says, on the host and in each container it runs, from its logins and its forgotten ones, with its `claude-code` written as `claude`. A test or scratch copy of ShiftLead must not write the machine's file; how it knows itself for one is that entry's to settle. A write that fails is reported and stops nothing.

## Consequences

- One launcher owns the file. Two on one machine would overwrite each other.
- A stale file can outlive its launcher. Where a folder it names is later deleted, past sessions are *cannot see* until the file is deleted, and the line names it.
- A login missing from the file, by a launcher's fault, has its past sessions as unseen as today, and nothing says so. Its live ones are seen.
- On a machine with no `/proc`, no process's home is known. The reaper removes nothing there, as today.
- More homes are read, so the index takes longer: Codex's store most, since the first line of every session file is read.

## Revisit triggers

- A second launcher that knows logins on the same machine: one file for each writer.
- A person with a second Gemini CLI or Codex home and no launcher: `grok-homes` made general.
- A container's sessions wanted from the host.
