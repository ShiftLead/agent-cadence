# User Attention Board — agent-cadence

Ledgerboard: 3
People: Paul

**This board keeps notes alone** (`Kind: fyi`, no `Due:`): something Paul may want to know, with nothing to do. What
Paul has to decide or do is on its ledger entry, in [the ledger](../ledger/README.md), and never here, and so is work a
session parked (cadence.md §3.3; this repo moved in TD-450). The `People:` line and the sweep stamps are in the ledger's
`README.md` too.

A session adds a note with `files/scripts/board_edit.py add --board docs/user_attention --kind fyi --text "<note>"` and
closes it with `board_edit.py done --board docs/user_attention --id <id> --why "<why>"`, which moves its file into
`archive/<YYYY-MM>/`; nothing is deleted, and nothing is written by hand. The rules are
[files/docs/cadence.md §3](../../files/docs/cadence.md#3-never-strand-work).

Kinds: `decide | act | look | watch | fyi` — the item format's five, which the closed items in `archive/` use. A new item
here is an `fyi`; the cadence check's `board` row refuses any other.

This directory is the live board of this repo (ledgerboard v3.0, TD-263), one file per item, `<id>.md`; the form is
ShiftLead/ledgerboard's `SPEC.md` (*The item file*). `files/docs/user_attention/README.md` is the *template* `adopt`
seeds into a new repo.
