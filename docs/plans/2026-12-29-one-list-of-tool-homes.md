# ADR 2026-12-29: a launcher writes one list of every login's folder, and every script that looks for sessions reads it beside what it reads today

**Status:** proposed. Class: **wide** (it changes what consumers run from the payload, and defines a file another repo writes), cap 6. Reach: **far-reaching** (its builds change `files/docs/cadence.md` and `files/docs/procedures/stranded-work.md`, both in this repo's `[far-reaching]`), so the Go is the person's. Record: `docs/reviews/TD-492.md`; in plain words, `docs/synopses/TD-492.md`.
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
- **In a container no pattern does.** ShiftLead puts a container's logins in `/shiftlead/profiles/<name>`, for every tool alike. The one container here has 822 Claude Code transcripts in four such folders, and its repo runs these scripts. With #613, a script run there from a session finds that session's own login through `CLAUDE_CONFIG_DIR` and misses the other three; run from a plain shell it misses all four. So the reaper, run in one login's session, does not see a live session of another.
- **A list kept by hand is not kept.** `grok-homes` has existed since 2026-12-17 and is not set on this machine, so 189 past Grok sessions in two homes are unseen. Another 180 of Gemini CLI's are, in two homes no setting can name.
- **A pattern cannot tell *not there* from *none*.** If a login's folder is on a disk that is not mounted, the pattern matches nothing and the answer reads as complete.

## Options

1. **Do nothing.** #613 covers Claude Code on a host. Containers, Gemini CLI and Codex stay unseen.
2. **A pattern for each tool.** One small change, no file and nothing for a launcher to do. It misses containers and any folder the person chose, takes in a copy of a home kept beside it, and needs a new guess for each tool.
3. **A setting in the machine's `cadence.toml` for every tool**, `grok-homes` made general. It names any folder, and depends on a person keeping it, which the one we have shows they do not.
4. **Read ShiftLead's own list.** Nothing new to write, but its shape is ShiftLead's to change, and another launcher's would be a second reader (§9.18.7's reason, which stands).
5. **A file of our own that a launcher writes** (chosen). It is exact, needs no person, works in a container, and can say that a folder is missing. It costs a format to keep, and a launcher that writes it.

## Decision

Proposed: **yes, there is a list**, read beside today's defaults, pattern and setting and never in place of them. So no session seen without the file is missed with it.

### 1. The file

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

- **`tool`** is this repo's word for it: `claude`, `codex`, `gemini` or `grok` (`BACKENDS`).
- **`folder`** is an absolute path, with no `~` and no pattern, and is **the value the tool's own variable takes**. So Gemini CLI's is the parent, and the reader adds `.gemini`. What a launcher sets and what `list_sessions.py` prints to resume are then the same string.
- **`forgotten`**, `true` or absent: section 3.
- **`format`** goes up only when an old reader would read the file wrongly. A new field does not raise it, and a reader ignores a field it does not know, since repos pinned at different versions read the one file.
- It holds no account, no label and no secret.

**Who writes it.** One launcher, never a person. It writes the whole file to a temporary file in the same directory and renames it into place, so a reader meets the old file or the new one. It makes the directory if it is missing. It writes when it starts, and again when a login is added or forgotten, or a listed login's folder is first made, each time only if the content differs. Writing at the start matters in a container, whose own home directory may be gone after a rebuild.

**A login is listed from the time its folder is first there**, and stays listed if the folder goes. So a listed folder that is missing was there once. A login that was set up and never signed in may have no folder, and holds no session.

### 2. What is read, for each tool

One function answers for all four tools: the homes to read, each once (links resolved), where each was named, and why the answer may be short. In order:

1. the default, always. Today Codex's is read only where the variable is unset, and so is Grok Build's unless a running process or `grok-homes` names it;
2. the folder the tool's variable names in this process. Gemini CLI's is new. A relative value is not read and is *cannot see*, as #613 has it;
3. the file's;
4. Claude Code's `~/.claude-*`, and Grok Build's `grok-homes` and running processes' homes.

#613's `claude_homes()` stays as it is to its callers, a list of paths with `~/.claude` first even where it is not there, and takes its paths from this function, so whatever asks it is given the file's homes too. Any other folder that is not there is left out of the homes, for every tool. Which missing ones make the answer short is section 3's to say, with `grok-homes` as today; this function gives that reason, and `claude_homes()` does not.

**The pattern is still read where the file is there.** A login made by hand is in no launcher's list. The price is what #613 accepted: a copy of a home kept under such a name is read as a home, and §1.14 says to name a copy otherwise.

**`grok-homes` stays**, for a home no launcher knows. No such setting is added for the other tools: a home made by hand is seen from a session that runs in it, through its variable, and Claude Code has the pattern.

**No file is no fault.** Nothing is printed, and the rest is read as listed.

### 3. When the answer is *cannot see*

As today, only for a tool the repo's `agents` lists, and what was found in other homes always stands beside it.

| what is met | past sessions | live sessions |
|---|---|---|
| the file cannot be opened, is not JSON of this shape, or has a higher `format` | *cannot see*, every tool | *cannot see*, Claude Code alone |
| one entry has no `folder` that is an absolute path | *cannot see*, its tool | the same, for Claude Code alone |
| one entry has no `tool` that is a string | as a file that cannot be read | as a file that cannot be read |
| a listed folder is not there | *cannot see*, its tool | nothing: no session is running from it |
| the same, `forgotten` | nothing | nothing |
| a listed folder is there and cannot be opened | *cannot see*, its tool | *cannot see*, for Claude Code and Grok Build, which keep a register of open sessions in it |
| a home is there and nothing has run in it | nothing: it is empty (for `~/.claude`, see below) | the same |
| none of a tool's homes is there, or for Claude Code none has the `projects/` or `sessions/` asked for | *cannot see*, as today | *cannot see*, as today |

- **Why live differs.** Claude Code's live sessions are known only from its homes, so a list that cannot be read may hide one, and the reaper then removes nothing. The other three are found in `/proc`, whatever home they use, once one home of the tool is there (section 5); where none is, the last row says *cannot see*.
- **A `~/.claude` with no `projects/` or no `sessions/` in it** is *cannot see* in #613, whatever another home has, and that stands but for one case. Where the file lists another Claude Code home, and that one has the folder asked for, such a `~/.claude` is empty: the launcher has said where the logins are. The container above is this case, and would otherwise say *cannot see* for ever.
- **The line names the file, its `written_by` and the folder**, so that the person knows which program to put right. The reaper's warning today says only that the register could not be read; it prints the reason too.
- **A `tool` that is not one of ours** is skipped and is no fault, since a launcher may know a tool that this version does not. `--homes` (section 5) shows it as *no backend*, which is how a misspelled name is found.

**A forgotten login** stays in the file with `"forgotten": true`. Its folder is read as any other, since a sweep wants its past sessions and someone may still run the tool there by hand. If the folder is deleted, nothing is said: the person meant it. A login added back loses the mark.

### 4. Containers

The file speaks for the machine it is on, as `~/.config` does (§9.10 says never to share it), and a container counts as one of its own. A launcher that runs sessions in a container writes a file inside it, with the paths as they are inside. The host's file leaves those logins out. So a script on the host still does not see a container's sessions, as today, and one inside the container now does.

### 5. Who reads it

| reader | what changes |
|---|---|
| `agent_sessions.py` | section 2's function, for live sessions, past ones, *did a session ever run here*, and the warnings that a tool's format has changed, which look in one home each (with #613, in each of Claude Code's) |
| `list_sessions.py`, the resume line | for every tool, a session outside the default home names its own, `GEMINI_CLI_HOME=<folder> gemini --resume …`, and one in the default home drops a variable that names another, as #613 does for Claude Code |
| `list_sessions.py --homes [--json]` (new) | prints each home: the tool, the folder, where it was named, and whether it was read or why not |
| the sweep's transcript scan (`stranded-work.md`) | takes the folders from `--homes` in place of a list written out in the procedure |
| the memory guard and the harvest | nothing here. TD-491 has the guard look for stray notes in every home `claude_homes()` names, which then takes in the file's. Which login's settings the guard and the harvest read is TD-491's own matter, and no list changes it |
| `check_tmp.py` | a temporary directory inside any of these homes is refused, as one inside `~/.claude` is. For Gemini CLI that is the `.gemini` folder. Where the list cannot be read it goes by the others and says so |
| the anchor guard, the reaper, the sweep row | nothing but the reaper's reason: they ask `agent_sessions.py` |

**A running Gemini CLI, Codex or Grok Build session is looked for in `/proc` where any of the tool's homes is there**, not only the default. Where none is, it is not looked for, as today: the tool is not on this machine as far as anyone can tell, and *cannot see* is said if the repo lists it.

### 6. The builds

- **TD-493**: the file's reader, section 2's function, section 3's rules, `--homes`, for Claude Code and Grok Build, which already read several homes; `check_tmp.py` and the reaper's reason; the format in `parity-pairs.md`; the rules (§1.13, §9.2, §9.18.7 and one new rule for the file), the sweep's procedure, the rationale and `cadence-changes.md`. After #613.
- **TD-494**, after TD-493: Gemini CLI and Codex read several homes, `/proc` as section 5 says, and the resume lines of the three tools other than Claude Code.
- **ShiftLead's half**, after TD-493, in its own ledger: write the file as section 1 says, on the host and in each container it runs, from its logins and its forgotten ones, with its `claude-code` written as `claude`. A test or scratch copy of ShiftLead must not write the machine's file. A write that fails is reported and stops nothing.

Each is safe to merge alone: with no file, a build only adds homes to what is read, and nothing found before it is lost.

## Consequences

- One launcher owns the file. Two on one machine would overwrite each other.
- A stale file can outlive its launcher. Where a folder it names is later deleted, *cannot see* is said until the file is deleted, and the line names it.
- A login missing from the file, by a launcher's fault, is as unseen as today, and nothing says so.
- More homes are read, so the index takes longer: Codex's store most, since the first line of every session file is read.

## Revisit triggers

- A second launcher that knows logins on the same machine: one file for each writer.
- A person with a second Gemini CLI or Codex home and no launcher: `grok-homes` made general.
- A container's sessions wanted from the host.
