---
name: ac-grind-team
description: The unattended ShiftLead team (ac-grind) that works agent-cadence's ledger on Paul's machine, and two gotchas about starting it
metadata:
  type: project
---

agent-cadence has an unattended ShiftLead team (the orchestrator was agentorc until 2026-10-11), `ac-grind` (ac-manager, ac-techlead, ac-grinder), (named dc-grind until 2026-10-29, renamed with the tool) defined in the ShiftLead home's `~/.shiftlead/settings.yml` (`teams.ac-grind`, flow `build`) since the home's cut-over on 2026-11-29; before it in this repo's `.shiftlead.yml` (in the machine's `org.yml` until 2026-10-03) with briefs in `docs/briefs/`, both taken out by TD-300. Started 2026-09-22 on a named lane; switched to `lane: free-pick` the same night (PR agent-cadence #108; Paul: entries filed mid-run must be workable without a restart). The exclusion is the ledger's own `**Blocked by:** decision (Paul)` field, read by `files/scripts/ledger.py --pickable` (TD-064, 2026-09-26; before that a hand-kept *Never pick* list in the grinder brief) — Paul rejected per-entry manual approval. Promoting an entry is a ledger edit, no restart.

**Why:** the design review filed 21 entries; the team is how they get worked without a person at the keyboard.

**How to apply:** each stage's session is briefed by ShiftLead's flow, so a rule for it goes in CLAUDE.md. An agent promote does not upgrade running records — after one, `ao team stop ac-grind --close` then `ao team start ac-grind` (a restart on 2026-09-22 was needed for the crash-restart supervision). Never `git add -A` in the main checkout while seats' worktrees exist unless `.claude/worktrees/` is gitignored (it is, since PR agent-cadence #96).
