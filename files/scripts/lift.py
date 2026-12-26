#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/lift.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""The person's lift of their ``decision (<person>)`` gate, as one narrow command (TD-340, cadence.md §2.4.7).

    agent-cadence lift TD-n --answer <label> [--by <person>] [--ledger DIR]

Only a session the person started and drives may run it: ``agent_sessions.person_session_refusal()`` is asked
once the arguments parse and before the ledger is read, and a ShiftLead session that is not theirs is refused with one line that names
the rule. Unlike
``ledger.py set --by`` it has no route for an unattended session: one that applies an answer the person already
recorded on the board (TD-260) uses ``set``. The check prevents accidents and proves nothing (that function
says why), so the ``gates`` row and review stay the backstop.

The lift itself is ``ledger.py set``'s, called here and never written twice, with its refusals (an archived
entry, an answer that does not lift, a Blocked by it cannot read): the gate leaves Blocked by (its other items
stay, in the writer's order), the Log gains ``gate lifted: … — by <person>; answer "<label>"``, and the covering board item
is answered and closed in the same write, so the record reads as a button press's does. Nothing is committed.
The gate names who lifts; ``--by`` picks one when the entry waits on more than one person.

In a repo whose ledger declares ``Ledgerboard: 4`` this is another name for ``ledger.py answer`` (TD-394): there is no
board item, and an answer that does not lift is written on the entry, for a session to act on.

Exit: ``ledger.py set``'s (0 written, its paths printed; 1 refused; 2 usage or an unknown or archived id; 4 a
write failed)."""
from __future__ import annotations

import argparse
import sys

import agent_sessions
import entry_id as I
import ledger as L
import ledgerboard as LB
from ledgerboard import ledger as LBL

RULE = "cadence.md §2.4.7: lifting a decision gate is the person's act, from a session they started and drive"


def say(text: str, code: int) -> int:
    print(f"lift: {text}", file=sys.stderr)
    return code


def whose(tid: str, people: list[str], given: str | None) -> tuple[str | None, str]:
    """(the person whose decision is lifted, "") among those the entry waits on, or (None, why not)."""
    if not people:
        return None, f"{tid} waits on no decision — there is nothing to lift"
    if given is None and len(people) > 1:
        return None, f"{tid} waits on {len(people)} decisions ({', '.join(people)}): give --by, whose this is"
    by = " ".join((given if given is not None else people[0]).split())
    person = next((p for p in people if p.lower() == by.lower()), None)
    return person, "" if person else f"{tid} waits on no decision ({by}), only on {', '.join(people)}'s"


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(prog="agent-cadence lift", allow_abbrev=False,
                                 description="lift your decision gate on an entry, from your own session")
    ap.add_argument("id", metavar="TD-n")
    ap.add_argument("--answer", required=True, help="your answer: one of the covering board item's Lifts: (Go when "
                    "it has none); in a repo at Ledgerboard: 4, any answer, as ledger.py answer takes it")
    ap.add_argument("--by", help="whose decision, when the entry waits on more than one person's")
    ap.add_argument("--ledger", help="a v2 directory; default: docs/ledger/ at the work tree's top")
    a = ap.parse_args(argv)
    if I.shaped(a.id) is None:
        ap.error(I.not_an_id(a.id))
    if not a.answer.strip():
        ap.error("--answer is empty: say which answer lifts the gate")
    # asked here as well as in set's lift, which lets a refused session apply a recorded answer (TD-260): not here
    why = agent_sessions.person_session_refusal()
    if why:
        return say(f"refused — {why}; nothing was written ({RULE})", 1)

    w = L._Writer.open("lift", a.ledger)
    if isinstance(w, int):
        return w
    if (tid := w.entry_id(a.id)) is None:
        return 2
    a.id = tid
    if w.moved():   # the entry holds the question and takes the answer: `answer` is the one writer of it (TD-394)
        return L.main(["answer", a.id, *([f"--by={a.by}"] if a.by is not None else []),
                       *([f"--ledger={a.ledger}"] if a.ledger else []), "--", a.answer])
    try:
        led = LBL.Ledger.open(str(w.ledger))
        path, _ = led.entry_file(a.id)
    except LBL.Unusable as e:
        return say(str(e), 2)
    text = led.files[path]
    person, why = whose(a.id, LB.parse_gates(LB.entries(text)[0]["blocked_raw"])["decisions"], a.by)
    if person is None:
        return say(why, 2)
    try:
        _, rest = LB._without(text, f"decision ({person})")
    except LB.Refused as e:
        return say(f"refused, nothing written — {e}", 1)
    # `=`: a label or a name is a value, whatever it starts with
    argv = [a.id, f"--blocked-by={rest}", f"--by={person}", f"--answer={a.answer}"]
    return L.main(["set", *argv] + ([f"--ledger={a.ledger}"] if a.ledger else []))


if __name__ == "__main__":
    sys.exit(main())
