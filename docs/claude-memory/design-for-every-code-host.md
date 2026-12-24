---
name: design-for-every-code-host
description: nothing the cadence does with a forge may work on GitHub alone; GitLab is the minimum, and Bitbucket and other common hosts are considered in every design
metadata:
  type: feedback
---

A design or build that touches the forge (its settings, scanning, checks, pull requests, links) works on GitHub and GitLab at least, by the repo's own `forge` setting, and its design says what Bitbucket and other common hosts get. A host we cannot read gets a plain *not checked*, never a silent pass.

**Why:** Paul, 2026-12-23, with the Go on TD-327, whose design had the script check GitHub's scanning and only print a line on GitLab: *"lets make sure we are not limiting our functionality to github. At a minimum gitlab should also be supported, with design consideration for other common code repos e.g. bitbucket"*. He had said the same that day of a ShiftLead design (shiftlead#TD-2418).

**How to apply:** before a design's first review, ask of each step what it does on GitLab, and on a host nothing here knows. Where a plan or tier differs, say so and check what the lower one does have. `files/scripts/forge.py` is where a host is told apart.
