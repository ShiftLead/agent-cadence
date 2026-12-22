<!-- SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/docs/procedures/lift-allow-rules.md
     Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR. -->

# Let your own session run `agent-cadence lift` without a prompt

**This is optional, and it is not a guard.** `agent-cadence lift TD-n --answer <label>` lifts your
`decision (<you>)` gate from a session you started and drive (cadence.md §2.4). A model CLI that asks
before it runs a command may ask about this one, or its safety check may refuse it. One allow rule,
which you add yourself, stops that. Without the rule everything still works: approve the prompt, or type the
command in a terminal.

An allow rule judges a command, not who sent it, so it reaches every session that reads the file it
is in, unattended ones too. What refuses an unattended session is the helper's own check, and it knows only
the sessions ShiftLead started (§2.4). If you run unattended sessions some other way under the same
account, leave the rule out: the CLI's own prompt is then the only check that stops one.

**You add it, by hand, once for each CLI on each machine.** No session adds it for you, and there is no skill
for this page. The seeded `.claude/settings.json` does not carry it either: that file is committed,
so the rule would widen permissions for everyone who works in the repo, and it would reach only repos adopted
after the change. A rule in your own user file covers every repo you have, those already on the
cadence included.

## The rule for each CLI

Each names `agent-cadence lift` and nothing wider. Do not allow `agent-cadence *`, and do not allow
`ledger.py set` with a wildcard over its flags: that command also reassigns and overrides gates.
Each form below was read from the CLI's own documentation on 2026-12-22; if one no longer works,
its source says what replaced it.

### Claude Code

In `~/.claude/settings.json`, add the string to the `allow` list, keeping what is there:

```json
{
  "permissions": {
    "allow": ["Bash(agent-cadence lift *)"]
  }
}
```

Auto mode reads allow rules before its safety check, and a narrow one like this stays in effect there.
Source: <https://code.claude.com/docs/en/permissions> (*Wildcard patterns*) and
<https://code.claude.com/docs/en/permission-modes> (*How the classifier evaluates actions*).

### Codex

In `~/.codex/rules/default.rules`, then restart Codex:

```python
prefix_rule(pattern = ["agent-cadence", "lift"], decision = "allow")
```

In Codex, `allow` also means the command runs outside the sandbox. To see that the rule matches:
`codex execpolicy check --rules ~/.codex/rules/default.rules -- agent-cadence lift TD-001 --answer Go`.
Source: <https://learn.chatgpt.com/docs/agent-configuration/rules>.

### Gemini CLI

In a file ending in `.toml` under `~/.gemini/policies/`, such as `~/.gemini/policies/agent-cadence.toml`:

```toml
[[rule]]
toolName = "run_shell_command"
commandPrefix = "agent-cadence lift"
decision = "allow"
priority = 100
```

It has to be the user directory: Gemini CLI does not read a repo's own `.gemini/policies/` today.
Source: <https://geminicli.com/docs/reference/policy-engine/>.

### Grok Build

In `~/.grok/config.toml`, adding to the `allow` list if there is one:

```toml
[permission]
allow = ["Bash(agent-cadence lift *)"]
```

Grok also reads the allow rules in `~/.claude/settings.json`, until you run its `/import-claude`, so the
Claude Code rule above may already cover it. The rules are read when a session starts, and `grok inspect` lists the files they came from.
Source: the guide Grok installs, `~/.grok/docs/user-guide/22-permissions-and-safety.md` (*Configuring
Permissions*, *Rule Matching Reference*).

## When it still asks

- The rule matches the command as written above. `agent-cadence -C <dir> lift …`, a full path to the
  launcher, and `agent-cadence run lift.py …` are other commands: run the lift from inside the repo.
- Joined to another command (`… && git commit …`) or sent to a file, the whole line is judged, not only the
  lift. Run the lift by itself.
- A deny or ask rule that matches wins over the allow rule (in Gemini CLI, the higher `priority` wins).
- `lift: refused — …` is not the CLI's prompt. It is the helper's answer, and no allow rule changes
  it: lift from a session you started and drive, or in a terminal.
