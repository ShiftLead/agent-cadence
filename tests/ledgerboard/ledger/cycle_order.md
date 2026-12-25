# Technical Debt

Ledgerboard: 2

## TD-801: One half of a cycle

**Priority:** Low
**Status:** Open
**Blocked by:** TD-802

## TD-802: The other half

**Priority:** Low
**Status:** Open
**Blocked by:** TD-801

## TD-803: High, waits on the cycle

**Priority:** High
**Status:** Open
**Blocked by:** TD-801

## TD-811: A parent that waits on its part

**Priority:** Low
**Status:** Open

## TD-812: The part, blocked by its parent

**Priority:** Low
**Status:** Open
**Blocked by:** TD-811
**Part of:** TD-811

## TD-813: High, waits on the part

**Priority:** High
**Status:** Open
**Blocked by:** TD-812

## TD-821: One half of the first cycle

**Priority:** Low
**Status:** Open
**Blocked by:** TD-822

## TD-822: The other half of the first cycle

**Priority:** Low
**Status:** Open
**Blocked by:** TD-821

## TD-823: One half of a second cycle, which waits on the first

**Priority:** Medium
**Status:** Open
**Blocked by:** TD-824, TD-822

## TD-824: The other half of the second cycle

**Priority:** Medium
**Status:** Open
**Blocked by:** TD-823

## TD-825: High, waits on the second cycle

**Priority:** High
**Status:** Open
**Blocked by:** TD-824

## TD-831: What a cycle waits on

**Priority:** Low
**Status:** Open

## TD-832: One half of a cycle that waits outside itself

**Priority:** Medium
**Status:** Open
**Blocked by:** TD-833, TD-831

## TD-833: The other half of that cycle

**Priority:** Medium
**Status:** Open
**Blocked by:** TD-832

## TD-834: High, waits on that cycle

**Priority:** High
**Status:** Open
**Blocked by:** TD-833
