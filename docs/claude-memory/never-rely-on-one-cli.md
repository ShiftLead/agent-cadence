---
name: never-rely-on-one-cli
description: What we build may not depend on what one coding CLI happens to do; Grok, Gemini, Codex or another may run in its place
metadata:
  type: feedback
---

Paul, 2026-12-31, on TD-507 here, where skipping a build was advised because Claude Code releases its own worktree locks: *"We cannot rely on claude code functionality - we could be using grok, gemini, codex, other down the road. We do need to make sure we do not break because of the individual functionality of a cli."* Asked that day whether to save it for this repo too, they said yes.

**Why:** a session may run on another tool later. A behaviour of one CLI is not ours to count on.

**How to apply** (the project manager's reading): "the CLI already does it" is no reason to leave a thing out, unless every CLI we support does it or nothing breaks where one does not. Prefer a way that works for any tool: git, a process, a file of our own. Where a tool's own behaviour gets in the way, make sure we still work with it, and with a tool that lacks it. A design, or a recommendation to the person, says what happens under each other tool. See [[design-for-every-code-host]], the same rule for code hosts, and [[try-the-tool-before-reviewing-a-design-on-it]].
