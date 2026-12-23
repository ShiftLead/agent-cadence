---
name: try-the-tool-before-reviewing-a-design-on-it
description: a design that rests on how an outside tool behaves (ruff, basedpyright, git) is settled by running the tool, not by more review rounds
metadata:
  type: feedback
---

When a design's claims are about how an outside tool behaves, run the tool on a fixture for each claim before a review reads it, and after a second counted Hold propose a split: build the part that can be tried in one repo, hold the rest.

**Why:** TD-317's lint design took nine rounds and about 2.4 million review tokens, and ended on Hold twice. Many findings were new cases in how the tools and their excuses behave. A few scratch runs then settled the last ones, and showed two of the reviewers' own fixes needed changing. Paul chose the split on 2026-12-23.

**How to apply:** mark each such claim *tried <date>, <tool> <version>* in the plan. Ask a reviewer to try claims, not to reason about them. Record: `docs/reviews/TD-317.md`.
