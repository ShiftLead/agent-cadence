#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/ledger_person.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""What needs the person, written on its ledger entry (TD-394): the commands ``ledger.py`` hands here.

    ledger.py ask TD-n --file FILE|- [--scope WORD] [--due D] [--person P] [--release TD-b …] [--session S]
    ledger.py step TD-n --step "…" | --last-step "…" [--look] [--context FILE|-] [--due D] [--doer D] [--person P] [--session S]
    ledger.py answer TD-n "<label>" [--until D] [--by P]
    ledger.py applied TD-n --why "…" [--session S]
    ledger.py found TD-n --why "…" [--what-was-done FILE|-] [--session S]
    ledger.py migrate-body [TD-n …] [--check] [--moved-from [COMMIT]] [--board DIR] [--id TD-n …]
    ledger.py take-board [--board DIR] [--own ITEM …] [--person P] [--id TD-n …]  |  take-board --put-back [--board DIR]

All but ``migrate-body`` are for a **moved** repo, one whose ledger declares ``Ledgerboard: 4``: there a question or a
step for the person is on one ledger entry, and the board holds notes alone (ShiftLead's design §4.4b). In any other
repo each is refused, naming the move. Every rule and every write is ledgerboard's (``plan_ask()`` and its kin, SPEC
*Asking, stepping and answering* and *Moving a repo*); what is here is what a writer of this repo adds: who may run it,
the rules for text a person reads (``person_text.py``, the names from the ledger's ``People:``), the ids a move files
under, origin's ledger as the gate's base, and what is printed.

``ask`` and ``step`` write the gate whole: what an earlier question or step had and this one does not give is gone, but
for the ``**Covers:**`` of a question, and each section or field that went is named. ``answer`` is the person's own: it is refused to
any session but one they started and drive (``agent_sessions.person_session_refusal()``, cadence.md §2.4.7), before the ledger is read. ``applied`` takes
off a gate whose answer a session has acted on, ``found`` a step a session has found done. ``answer`` and ``found`` archive
the entry after a last step: where it holds no *What was done* (cadence.md §2.8) they say so, with the commands that add it.
``found`` alone takes the section: an answer's pull request passes with no review only as ledgerboard's own write (§4.6.1).

After a write that lets work go, the entries a session can now take are named: read them first.

A session's name, where the Log records one, is ``--session``, else ``$SHIFTLEAD_SESSION``, else ``$AGENT_NAME``.
Nothing is committed. Exit, by the ledger writers' one table: 0 written; 1 refused (``take-board``: an item is left for the session;
``migrate-body``: an entry refused, or under ``--check`` one would change); 2 usage, or the ledger or an id cannot be
used, or no id was taken; 4 a write failed, every file restored."""
from __future__ import annotations

import argparse
import contextlib
import os
import shlex
import sys
import tempfile
from collections.abc import Callable, Iterator, Mapping, Sequence
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import entry_id as I  # sibling SYNC script: the form of an entry's id
import ledger as L  # sibling SYNC script: a writer's ledger, its base and its refusals
import ledgerboard as LB  # sibling SYNC package: the formats
from ledgerboard import ledger as LBL  # and its ledger writer

Takes = list[tuple[str, "str | None"]]
QUESTION_HELP = ("the question from a file, or - for stdin: **Ask:** (one line, one plain question), and where they "
                 "help **Context:**, **Recommended:**, **Caveats:**, **Covers:**, **Lifts:** and **Answers:**, each "
                 "section opening its own paragraph")
STEP_HELP = "the step, one plain sentence; work is left on the entry after it"
LAST_HELP = "the step, one plain sentence; nothing is left after it, so Done archives the entry"
SENTENCES = frozenset({"ask", "step", "last step"})   # what is asked: one takes another's place, so none is ever dropped

GIVES = {   # the option that gives a part of a question or a step again; one with none has no place on what is written
    "ask": {**dict.fromkeys(("Context", "Recommended", "Caveats", "Lifts", "Answers"), "--file"), "Due": "--due", "Scope": "--scope"},
    "step": {"Context": "--context", **dict.fromkeys(("Recommended", "Caveats"), "its words in --context"), "Due": "--due", "Doer": "--doer"}}


def session_name(given: str | None) -> str | None:
    """Who the Log records as the session: what was given, else the environment's, else None (the writer says so)."""
    return next((s.strip() for s in (given, os.environ.get("SHIFTLEAD_SESSION"), os.environ.get("AGENT_NAME"))
                 if s and s.strip()), None)


def pickable_now(w: L._Writer, led: LBL.Ledger) -> set[str]:
    text, arch = led.texts()
    got = L.pickable(text, arch, w.roster, rank_text=led.rank(), today=w.today)
    return {r["id"] for r in got["entries"] if r["pickable"]}


def planned(w: L._Writer, make: Callable[[LBL.Ledger, LBL.Ledger | None], LBL.Plan],
            ends: str | None = None) -> tuple[LBL.Ledger, LBL.Plan] | int:
    """(the ledger, the plan ``make`` gives over it and its base at origin/<default>), or the exit code, said. ``ends`` is
    the entry whose answer the plan may end, for ``unlanded()``."""
    try:
        led, base = w.lb_ledgers()
        plan = make(led, base)
        if ends:
            plan.info["unlanded"] = unlanded(w, led, base, plan, ends)
        return led, plan
    except LBL.Unusable as e:
        return w.say(w.cmd, str(e), 2)
    except LB.Refused as e:
        return w.say(w.cmd, f"refused, nothing was written — {e}", 1)


def answer_stands(text: str, gate: str, ledger: str) -> bool:
    """Whether an answer of the person's that answers something stands on ``gate`` in the entry ``text``: not *Not
    clear*, nor a text the preamble of ``ledger`` declares under ``Not answers:``. The merge check asks it too."""
    nothing = LB.ledger_not_answers(ledger)
    said = LB.answer_standing(text, gate, nothing)
    return said is not None and not LB._answers_nothing(said["words"], nothing)


def unlanded(w: L._Writer, led: LBL.Ledger, base: LBL.Ledger | None, plan: LBL.Plan, tid: str) -> list[str]:
    """What to say where the merge check would refuse ``plan`` (TD-513): it takes off ``tid`` a gate whose answer, which
    ``led`` has, origin's default branch, as last fetched, does not. An entry or a gate that is not there yet is no gate
    lost, so nothing is said of it. A warning alone, since that copy may be old."""
    try:
        path, archived = base.entry_file(tid) if base else ("", True)
    except LBL.Unusable:   # an entry this branch filed
        return []
    if base is None or archived:
        return []
    here = led.entry_file(tid)[0]
    text, there, after = led.files[here], base.files[path], plan.changes.get(here)
    return [f"the person's answer on {tid} is not on {w.ref} as last fetched. The merge check's `gates` row refuses a pull request "
            "that ends an answer the default branch does not hold: land the answer first, in a pull request of its own, then merge "
            "the default branch into this one (cadence.md §3.5.8)"
            for _, _, gate in LB._gates_of(text)
            if answer_stands(text, gate, led.texts()[0]) and LB._holds(there, gate) and not LB._holds(after, gate)
            and not answer_stands(there, gate, base.texts()[0])]


def write(w: L._Writer, led: LBL.Ledger, plan: LBL.Plan) -> int:
    """Make the plan's write and say it: the paths on stdout, and on stderr its notes and what it lets go. A file that
    moved is staged with what the same write changed, as ``archive`` stages it. The exit code: 0, or 4."""
    gone = [p for p, t in plan.changes.items() if t is None]
    before = pickable_now(w, led)
    try:
        written = LBL.apply(plan)
    except OSError as e:
        return w.say(w.cmd, f"the write failed, every file restored: {e}", 4)
    if gone:
        for p in plan.changes:
            L._git(w.root, "add", "-A", "--", p)
    for p in written:
        if p not in gone:
            print(p)
    say_plan(w, plan)
    freed = sorted(pickable_now(w, led.overlay(plan.changes)) - before, key=I.number)
    if freed:
        w.say(w.cmd, f"check — this lets go: {', '.join(freed)}. A session can take each at once, so read them now", 0)
    for p in gone:
        for ln in L._links_to(w.root, Path(p).name):
            w.say(w.cmd, f"check — a link to the moved file, left as it was: {ln[:200]}", 0)
    return 0


def dropped(before: str, after: str, released: bool) -> list[str]:
    """What the entry ``before`` held and ``after`` does not, by name: each section, then each header field. What is asked
    is replaced, so it is none of them, and nor is a Covers whose parts the write let go, which ``say_plan()`` says."""
    def held(text: str) -> list[str]:
        return [*LB._sections_of(text), *LB.entries(text)[0]["fields"]]
    kept = {*held(after), *SENTENCES, *(["covers"] if released else [])}
    return [k.capitalize() for k in held(before) if k not in kept]


def write_asked(w: L._Writer, led: LBL.Ledger, plan: LBL.Plan, tid: str) -> int:
    """``write()`` for ``ask`` and ``step``, which write the gate whole: what stood and was not given again is named."""
    path = led.entry_file(tid)[0]
    after = plan.changes.get(path)
    gone = dropped(led.files[path], after, bool(plan.info.get("released"))) if after is not None else []
    code = write(w, led, plan)
    if code == 0 and gone:
        gives = dict(GIVES[w.cmd])
        if w.cmd == "step" and "ask" not in {*LB._sections_of(led.files[path]), *LB.entries(led.files[path])[0]["fields"]}:
            gives |= {"Lifts": "--look", "Answers": "--look"}   # an earlier look's; an earlier question's have no place on a step
        named = [f"{n} ({gives[n]})" if n in gives else n for n in gone]
        w.say(w.cmd, f"check — {tid}'s {w.cmd} is written whole, and this call did not give what stood there: {', '.join(named)} "
                     f"{'is' if len(gone) == 1 else 'are'} gone."
                     + (f" Where one still holds, write the {w.cmd} again with the option beside it" if gives.keys() & set(gone) else ""), 0)
    return code


def say_undone(w: L._Writer, plan: LBL.Plan, ledger: str | None, whose: str) -> None:
    """Where ``plan`` archived an entry that holds no *What was done*, say so, and the two commands that add it. ``ledger``
    is the ``--ledger`` given, ``whose`` says which session adds it, and where."""
    text = plan.changes[plan.info["moved"]["to"]] if plan.info["archived"] else None
    if text is None or any(LB._sections_of(text).get(LB._section_key(L.DONE_SECTION), [])):
        return
    tid, at = plan.info["id"], f" --ledger {shlex.quote(ledger)}" if ledger else ""
    w.say(w.cmd, f"check — {tid} is archived with no *{L.DONE_SECTION}* section, which cadence.md §2.8 wants of all but a design "
                 f"with a synopsis. {whose}: `ledger.py reopen {tid} --why \"to add what was done\"{at}`, then `ledger.py archive {tid} "
                 f"--why \"what was done is added\" --as-is --what-was-done FILE{at}`", 0)


def say_plan(w: L._Writer, plan: LBL.Plan) -> None:
    """What a plan's own record says: its notes, an answer that has not landed, the covered parts it lets go, and the
    live checks of an archive."""
    info = plan.info
    for n in info.get("notes", []):
        w.say(w.cmd, f"note — {n}", 0)
    for n in info.get("unlanded", []):
        w.say(w.cmd, f"check — {n}", 0)
    if released := info.get("released"):
        w.say(w.cmd, f"check — the question no longer holds {', '.join(released)}: its gate came off each", 0)
    if gated := info.get("gated"):
        w.say(w.cmd, f"note — each live check that waited on {info['id']} now waits until the build is live: "
                     f"{', '.join(gated)}", 0)
    if let_go := info.get("let_go"):
        w.say(w.cmd, f"check — live checks let go: {', '.join(let_go)} waited on {info['id']}, and the ledger has no "
                     "`Live ref:` line to hold them until the build is live", 0)


def _parser(cmd: str, says: str, *, entry: bool = True) -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(prog=f"ledger.py {cmd}", description=says)
    if entry:
        ap.add_argument("id", metavar="TD-n")
    return ap


def _asking_flags(ap: argparse.ArgumentParser) -> None:
    ap.add_argument("--due", metavar="YYYY-MM-DD", help="the day it is wanted by")
    ap.add_argument("--person", help="who it is for; default: the one name the ledger's People: line lists")


def _session_flag(ap: argparse.ArgumentParser, why: str) -> None:
    ap.add_argument("--session", help=f"your session's name, {why}; default: $SHIFTLEAD_SESSION, else $AGENT_NAME")


def _opened(ap: argparse.ArgumentParser, argv: list[str], cmd: str) -> tuple[argparse.Namespace, L._Writer] | int:
    """The arguments and the moved ledger's writer, the typed id spelled as its entry has it; or the exit code, said."""
    ap.add_argument("--ledger", help="a v2 directory; default: docs/ledger/ at the work tree's top")
    a = ap.parse_args(argv)
    if typed := getattr(a, "id", None):
        a.id = L._shaped(ap, typed)
    if cmd == "answer" and (code := not_the_person()):
        return code
    w = L._Writer.open(cmd, a.ledger)
    if isinstance(w, int):
        return w
    if not w.moved():
        return w.not_moved(cmd)
    if typed and (tid := w.entry_id(a.id)) is None:
        return 2
    if typed:
        a.id = tid
    return a, w


def not_the_person() -> int:
    """1, said, where the running session is not the person's own; 0 where it is."""
    import agent_sessions  # the session adapter: who is running this
    if why := agent_sessions.person_session_refusal():
        return L._Writer.say("answer", f"refused — {why}; nothing was written. An answer is the person's own act, from a "
                                       "session they started and drive (cadence.md §2.4.7)", 1)
    return 0


def ask(argv: list[str]) -> int:
    ap = _parser("ask", "ask the person a question on an open entry, in one write: the gate, the question and all it "
                        "comes with, an earlier question replaced whole, each section or field of it that is not given again named (a "
                        "repo at Ledgerboard: 4). Refused beside a step, or another person's question, that has no answer yet, and for a person the ledger's People: does not list")
    ap.add_argument("--file", required=True, metavar="FILE", help=QUESTION_HELP)
    ap.add_argument("--scope", metavar="WORD", help="the scope a delegate may answer it under; without it no delegate may")
    ap.add_argument("--release", nargs="+", action="extend", default=[], metavar="TD-b",
                    help="covered parts this question lets go; refused until the person has answered, Not clear aside")
    _asking_flags(ap)
    _session_flag(ap, "needed with --release or in another gate's place")
    got = _opened(ap, argv, "ask")
    if isinstance(got, int):
        return got
    a, w = got
    release = [L._shaped(ap, t) for t in a.release]
    question = L._read_body(ap, "--file", a.file)
    if L.question_refused(w, question) is None:
        return 1
    done = planned(w, lambda led, base: LBL.plan_ask(led, a.id, question, person=a.person, scope=a.scope, due=a.due,
                                                     session=session_name(a.session), release=release, base=base,
                                                     resolve=w.roster.resolver, today=w.today), ends=a.id)
    return done if isinstance(done, int) else write_asked(w, *done, a.id)


def step(argv: list[str]) -> int:
    ap = _parser("step", "give the person a step on an open entry, in one write, an earlier step replaced whole: its Context, "
                         "Recommended, Caveats, Due and Doer go where this call does not give them, and each that went is "
                         "named (a repo at Ledgerboard: 4). Refused beside a question, or another person's step, that has no "
                         "answer yet, and for a person the ledger's People: does not list")
    which = ap.add_mutually_exclusive_group(required=True)
    which.add_argument("--step", help=STEP_HELP)
    which.add_argument("--last-step", help=f"{LAST_HELP}; prints what waits on the entry, which waits for the step too")
    ap.add_argument("--look", action="store_true", help="the step is a look, answered Works or Not right: <what>")
    ap.add_argument("--context", metavar="FILE", help="what the person needs to know, from a file, or - for stdin")
    ap.add_argument("--doer", help="who could do it in the person's place: a repo, or `team <team>`")
    _asking_flags(ap)
    _session_flag(ap, "needed in another gate's place")
    got = _opened(ap, argv, "step")
    if isinstance(got, int):
        return got
    a, w = got
    sentence, last = (a.step, False) if a.last_step is None else (a.last_step, True)
    context = L._read_body(ap, "--context", a.context) if a.context is not None else None
    if L._person_text(w, "step", step=sentence, context=context):
        return 1
    done = planned(w, lambda led, base: LBL.plan_step(
        led, a.id, sentence, person=a.person, last=last, look=a.look, context=context, due=a.due, doer=a.doer,
        session=session_name(a.session), base=base, resolve=w.roster.resolver, today=w.today), ends=a.id)
    if isinstance(done, int):
        return done
    code = write_asked(w, *done, a.id)
    on = done[1].info.get("waiting_on") or {}
    said = [(what, ids) for what, ids in (("open entries wait on it", on.get("blocked")),
                                          ("it is Part of", [on["parent"]] if on.get("parent") else []),
                                          ("open entries wait on that one", on.get("parent_blocked"))) if ids]
    if code == 0 and said:
        w.say("step", f"check — {a.id} stays open until the step is done, and so does what waits on it: "
                      + "; ".join(f"{what}: {', '.join(ids)}" for what, ids in said)
                      + ". Where one needs only the merge, file the step as an entry of its own: `ledger.py new --last-step`", 0)
    return code


def answer(argv: list[str]) -> int:
    ap = _parser("answer", "answer the question or the step on an entry, from your own session (a repo at Ledgerboard: 4). "
                           "Refused in any session but one the person started and drives. An answer that lifts (Done, a "
                           "look's Works, one of the Lifts, Lift the hold) takes the gate off, and archives the entry after a last step; where "
                           f"that entry holds no {L.DONE_SECTION} (cadence.md §2.8) it says so and names the commands that add it, "
                           "for the session whose work it was: an answer takes no such words itself")
    ap.add_argument("words", metavar="<label>", help="one of the entry's answers, Done for a step, \"Not yet\", or your own words")
    ap.add_argument("--until", metavar="YYYY-MM-DD", help="with \"Not yet\" alone: the day to be asked again; default: 30 days on")
    ap.add_argument("--by", help="who answers; default: the person the gate names")
    got = _opened(ap, argv, "answer")
    if isinstance(got, int):
        return got
    a, w = got
    by = a.by or w.gate_person(a.id)
    done = planned(w, lambda led, base: LBL.plan_answer(led, a.id, a.words, by, until=a.until, base=base,
                                                        resolve=w.roster.resolver, today=w.today))
    if isinstance(done, int):
        return done
    code = write(w, *done)
    info = done[1].info
    if code == 0:
        said = {"lifted": "is taken off", "answered": "is answered, and a session takes it from here",
                "waiting": "waits, and is asked again on the day the Log says"}[info["outcome"]]
        w.say("answer", f"{info['gate']} on {info['id']} {said}" + ("; the entry is archived" if info["archived"] else ""), 0)
        say_undone(w, done[1], a.ledger, "The session whose work it was adds it in its own pull request, never in this answer's")
    return code


def ended(argv: list[str], cmd: str) -> int:
    """``applied`` and ``found``: the two ways a session takes a person's gate off."""
    says, why, make = {
        "applied": ("take off a gate whose answer you have acted on (a repo at Ledgerboard: 4). Refused where no answer of "
                    "the person's stands, or the one that does is Not clear; and on a covered part, naming the entry that covers it. "
                    "The answer must be on the default branch first, landed in a pull request of its own: where the question is "
                    "there and the answer is not, this warns, and the merge check refuses the pull request (cadence.md §3.5.8)",
                    "one line: what was done with the answer", LBL.plan_applied),
        "found": ("take off a step you have found done, whoever did it; a last step archives the entry, its "
                  f"{L.DONE_SECTION} (cadence.md §2.8) written with --what-was-done; where it holds none this says so and names "
                  "the commands that add it (a repo at Ledgerboard: 4). Refused on a question, on a look, and on a step the "
                  "person has answered, which `applied` ends",
                  "one line: what was done, where, and what you read to see it", LBL.plan_found)}[cmd]
    ap = _parser(cmd, says)
    ap.add_argument("--why", required=True, help=why)
    if cmd == "found":
        L.done_flag(ap, "refused where this does not archive the entry")
    _session_flag(ap, "which the Log records")
    got = _opened(ap, argv, cmd)
    if isinstance(got, int):
        return got
    a, w = got
    if (me := session_name(a.session)) is None:
        return w.say(cmd, "say which session you are: --session (no $SHIFTLEAD_SESSION and no $AGENT_NAME is set)", 2)
    summary = L.done_text(ap, a.what_was_done) if cmd == "found" else None

    def plan(led: LBL.Ledger, base: LBL.Ledger | None) -> LBL.Plan:
        got = make(led, a.id, a.why, me, base=base, resolve=w.roster.resolver, today=w.today)
        if summary is None:
            return got
        if not got.info["archived"]:
            raise LB.Refused(f"--what-was-done is for an entry this archives, and {a.id} stays open: its step is not a last "
                             "step, or a part of it or another gate is open. Run it again without the option")
        return make(L.with_done(w, led, base, a.id, summary), a.id, a.why, me, base=base, resolve=w.roster.resolver, today=w.today)
    done = planned(w, plan, ends=a.id)
    if isinstance(done, int):
        return done
    code = write(w, *done)
    if code == 0 and cmd == "found":
        say_undone(w, done[1], a.ledger, "Add it in this same pull request")
    return code


# -- moving a repo -----------------------------------------------------------------------------------------------


def provisional(w: L._Writer, n: int) -> Takes:
    """``n`` ids nobody holds, to plan a write with before any is taken: a refusal then spends none."""
    top = max(LB.heading_nums(w.text) | LB.heading_nums(w.arch), default=0)
    return [(I.spell(top + i, w.names[0]), None) for i in range(1, n + 1)]


def real_ids(w: L._Writer, given: Sequence[str], need: int) -> Takes | int:
    """``need`` ids for the entries a move files: the ``given`` ones, taken already, then new takes; or the exit code."""
    takes: Takes = []
    for t in given[:need]:
        got = L._given_take(w, t)
        if isinstance(got, int):
            return got
        takes.append(got)
    if len(takes) < need and not L._gives_ours(w, w.cmd):
        return 2
    while len(takes) < need:
        got = L._take_ids(w, min(need - len(takes), 10))
        if isinstance(got, int):
            name_taken(w.cmd, takes)
            return got
        takes += got
    return takes


def name_taken(cmd: str, takes: Takes) -> None:
    """Name the ids a run took and could not use, so that the next run files under them."""
    if takes:
        L._Writer.say(cmd, "taken and not used, for the next run: " + " ".join(f"--id {t}" for t, _ in takes), 0)


def _id_flag(ap: argparse.ArgumentParser) -> None:
    ap.add_argument("--id", action="append", default=[], dest="taken", metavar="TD-n",
                    help="an id already taken from the counter, for an entry this files, in place of a new take; repeatable")


def _board_dir(w: L._Writer, given: str | None) -> Path | None:
    """The board's directory: the one given (or the stub that names it), else the repo's own, None where it has none."""
    if given is None:
        d = w.root / LB.BOARD_DIR
        return d if d.is_dir() else None
    p = Path(given)
    return p.with_suffix("") if p.suffix == ".md" and p.with_suffix("").is_dir() else p


def _commit(w: L._Writer, given: str) -> str | None:
    """The full id of ``given``, or with "" of where this branch left origin's default branch; None where git has none."""
    out = L._git(w.root, "rev-parse", "--verify", "-q", f"{given}^{{commit}}") if given else L._git(w.root, "merge-base", w.ref, "HEAD")
    return out.strip() if out and out.strip() else None


def _repo_name(w: L._Writer) -> str:
    """This repo's name, as another's ``<repo>#TD-n`` gives it."""
    url = (L._git(w.root, "remote", "get-url", "origin") or "").strip()
    return (LB.origin_path(url) or w.root.name).rpartition("/")[2]


class Said(Exception):  # noqa: N818  # not an error: the run ends, its reason printed already
    """The run ends with ``code``, which the caller has said why."""

    def __init__(self, code: int) -> None:
        super().__init__(code)
        self.code = code


def rewrite_flags(ap: argparse.ArgumentParser, cmd: str) -> None:
    """What ``migrate-body`` takes for a move, beyond ``fmt``'s flags."""
    if cmd != "migrate-body":
        return
    ap.add_argument("--moved-from", nargs="?", const="", metavar="COMMIT",
                    help="the first step of a repo's move to Ledgerboard: 4: write the `Moved from:` line, COMMIT the one this branch "
                         "left the default branch at (the default)")
    ap.add_argument("--board", metavar="DIR", help="in a ledger at 4, before take-board: the board whose People: line is "
                                                   "read; default: the repo's own")
    _id_flag(ap)


def migrate_plan(ledger: str, a: argparse.Namespace) -> LBL.Plan:
    """``migrate-body``'s plan (TD-283), with what it gains for a move. Raises LBL.Unusable as the package does, and
    Said."""
    ids, moved_from, board = a.ids, a.moved_from, a.board
    led = LBL.Ledger.open(ledger)
    moved = L.is_moved(led.texts()[0])
    if not moved and moved_from is None:
        if board is not None or a.taken:
            raise LBL.Unusable(f"--board and --id are for a ledger that declares `Ledgerboard: {LB.MOVED_MAJOR}`: "
                               f"{L.HOW_TO_MOVE}")
        return LBL.plan_migrate_body(led, ids)
    w = L._Writer.open("migrate-body", ledger)
    if isinstance(w, int):
        raise Said(w)
    typed, ids = ids, [t for t in map(w.entry_id, ids) if t is not None]
    if len(ids) < len(typed):
        raise Said(2)
    commit = None
    if moved_from is not None and (commit := _commit(w, moved_from)) is None:
        raise LBL.Unusable(f"--moved-from: git finds no commit {moved_from!r}" if moved_from else
                           f"--moved-from: git finds no commit this branch and {w.ref} share — name it")
    kw: dict = {"today": w.today, "moved_from_commit": commit}
    if moved:
        own = _board_dir(w, board)
        # with its People: line the ledger has all the lines a move carries over: take-board has run, or there was no board
        kw["board"] = str(own) if own and (board is not None or LB.ledger_people(w.text) is None) else None
    plan = LBL.plan_migrate_body(led, ids, takes=provisional(w, _gates_beyond_one(w)), **kw)
    need = len(plan.info.get("parted", []))
    if a.check or not need:
        return plan
    takes = real_ids(w, a.taken, need)
    if isinstance(takes, int):
        raise Said(takes)
    try:
        plan = LBL.plan_migrate_body(led, ids, takes=takes, **kw)
    except (LBL.Unusable, LB.Refused):
        name_taken("migrate-body", takes)
        raise
    plan.info["taken"] = takes
    return plan


def _gates_beyond_one(w: L._Writer) -> int:
    """At most how many entries a parting files: each person's gate past the first on its entry."""
    gates = (LB.parse_gates(e["blocked_raw"], moved=True) for e in LB.entries(w.text))
    return sum(max(0, len(g["decisions"]) + len(g["steps"]) - 1) for g in gates)


def say_migrated(plan: LBL.Plan, check: bool) -> None:
    """What ``migrate-body`` says beyond ``fmt``'s lines, on a repo that is moving."""
    say = L._Writer.say
    if commit := plan.info.get("moved_from"):
        say("migrate-body", f"{'would write' if check else 'wrote'} `Moved from: {commit}`; next, {L.NEXT_IN_MOVE}", 0)
    for r in plan.info.get("parted", []):
        say("migrate-body", f"check — {r['from']} waited on two people: {r['person']}'s question "
                            f"{'would go' if check else 'is now'} on {'an entry of its own' if check else r['id']}; read it", 0)


def take_board(argv: list[str]) -> int:
    ap = _parser("take-board", "move the board's open items onto the ledger, the last step of a repo's move to Ledgerboard: 4, and "
                               "close each there. Run it again until it exits 0: it takes what is left, and lists each "
                               "item a session must settle by hand. Refused before migrate-body has nothing left to do", entry=False)
    ap.add_argument("--board", metavar="DIR", help=f"the board's directory; default: {LB.BOARD_DIR}/")
    ap.add_argument("--own", action="append", default=[], metavar="ITEM",
                    help="the id of a listed item that asks something else than its entry does: file it as an entry of its own; repeatable")
    ap.add_argument("--person", help="whom an item is for, where nothing names them")
    ap.add_argument("--put-back", action="store_true",
                    help="after a rebase: undo the move for what the default branch has changed since it was made, then run "
                         "migrate-body and take-board again")
    _id_flag(ap)
    got = _opened(ap, argv, "take-board")
    if isinstance(got, int):
        return got
    a, w = got
    if a.put_back and (a.own or a.taken or a.person):
        ap.error("--put-back takes --board alone")
    board = _board_dir(w, a.board)
    if a.put_back:
        return put_back(w, board)
    if board is None:
        return w.say("take-board", "this repo keeps no board: there is nothing to move", 0)
    return move_board(w, board, a)


def move_board(w: L._Writer, board: Path, a: argparse.Namespace) -> int:
    """``take-board``'s one write: planned under ids nobody took, so a refusal spends none, then under real ones."""
    repo = _repo_name(w)

    def make(takes: Takes) -> Callable[[LBL.Ledger, LBL.Ledger | None], LBL.Plan]:
        return lambda led, base: LBL.plan_take_board(led, str(board), takes=takes, own=a.own, person=a.person, repo=repo,
                                                     base=base, resolve=w.roster.resolver, today=w.today)
    spare = provisional(w, sum(1 for p in board.glob("*.md") if p.name != LB.BOARD_README))   # at most one an item
    done = planned(w, make(spare))
    if isinstance(done, int):
        return done
    takes: Takes = []
    if need := len(spare) - len(done[1].info["unused"]):
        got = real_ids(w, a.taken, need)
        if isinstance(got, int):
            return got
        takes = got
        done = planned(w, make(takes))
        if isinstance(done, int):
            name_taken("take-board", takes)
            return done
    if done[1].changes and (code := write(w, *done)):
        name_taken("take-board", takes)
        return code
    return say_moved(w, done[1])


ROW_SAYS = {"note": "a note, left on the board", "machine": "closed: the home's own record holds it",
            "lifted": "closed: {id}'s question was answered", "question": "moved onto {id}'s question",
            "step": "moved onto {id} as its step", "filed": "filed as {id}"}


def say_moved(w: L._Writer, plan: LBL.Plan) -> int:
    """Each item and where it went; then what a session must settle by hand, and 1 where there is any."""
    for r in plan.info["rows"]:
        row = str(r["row"])
        w.say("take-board", f"{r['item']}: {ROW_SAYS.get(row, row).format(id=r['id'])}", 0)
        if row == "step":
            w.say("take-board", f"check — {r['id']}: where nothing else is left on it, write the step again with "
                                f"`ledger.py step {r['id']} --last-step`", 0)
    listed = plan.info["listed"]
    for r in listed:
        w.say("take-board", f"{r['item']}: left on the board — {r['why']}", 1)
    if listed:
        return w.say("take-board", f"{len(listed)} item(s) left to settle; then run take-board again", 1)
    return w.say("take-board", "the board holds notes alone", 0)


@contextlib.contextmanager
def _trees(w: L._Writer, commits: Mapping[str, str], paths: Sequence[str]) -> Iterator[dict[str, str]]:
    """{name: a directory holding ``paths`` as that commit has them}, removed on leaving."""
    with tempfile.TemporaryDirectory(prefix="ledger-put-back-") as tmp:
        for name, commit in commits.items():
            Path(tmp, name).mkdir()
            for p in paths:
                io = L.git_io(w.root, commit, p)
                if io is None:
                    raise LBL.Unusable(f"git cannot list {p} at {commit}")
                _copy_out(io, p, Path(tmp, name))
        yield {name: str(Path(tmp, name)) for name in commits}


def _copy_out(io: tuple[LB.Ls, LB.Read], path: str, to: Path) -> None:
    """The directory ``path`` of the tree ``io`` reads, written under ``to``; nothing where the tree has none."""
    for name in io[0](path) or []:
        p = f"{path}/{name.rstrip('/')}"
        if name.endswith("/"):
            _copy_out(io, p, to)
            continue
        text = io[1](p)
        if text is None:
            raise LBL.Unusable(f"git cannot read {p}")
        (to / p).parent.mkdir(parents=True, exist_ok=True)
        (to / p).write_text(text, encoding="utf-8")


@contextlib.contextmanager
def _at_top(w: L._Writer) -> Iterator[None]:
    """The package reads both trees at the paths its ledger was opened by, so those must be relative to the top."""
    was = Path.cwd()
    os.chdir(w.root)
    try:
        yield
    finally:
        os.chdir(was)


def put_back(w: L._Writer, board: Path | None) -> int:
    """``take-board --put-back``: ``plan_put_back()`` between the commit ``Moved from:`` names and where this branch now
    leaves the default branch."""
    then, now = LB.moved_from(w.text), _commit(w, "")
    if then is None or now is None:
        return w.say("take-board", "the ledger has no `Moved from:` line" if then is None
                     else f"git finds no commit this branch and {w.ref} share", 2)
    if _commit(w, then) is None:
        return w.say("take-board", f"git does not have {then}, which `Moved from:` names: fetch it", 2)
    if board and not board.resolve().is_relative_to(w.root.resolve()):
        return w.say("take-board", f"--board {board} is not in this repo", 2)
    rel = board.resolve().relative_to(w.root.resolve()).as_posix() if board else None
    try:
        with _trees(w, {"then": then, "now": now}, [w.rel, *([rel] if rel else [])]) as at, _at_top(w):
            led = LBL.Ledger.open(w.rel)
            plan = LBL.plan_put_back(led, rel, then=at["then"], now=at["now"], commit=now, repo=_repo_name(w))
            LBL.apply(plan)
            for p in plan.changes:
                L._git(w.root, "add", "-A", "--", p)
    except LBL.Unusable as e:
        return w.say("take-board", str(e), 2)
    except LB.Refused as e:
        return w.say("take-board", f"refused, nothing was written — {e}", 1)
    except OSError as e:
        return w.say("take-board", f"the write failed, every file restored: {e}", 4)
    for d in plan.info["differs"]:
        w.say("take-board", f"check — the default branch {d['change']} {d['what']} {d['id']}", 0)
    for p in plan.changes:
        print(w.root / p)
    return w.say("take-board", "next: `ledger.py migrate-body`, then `ledger.py take-board`", 0)


COMMANDS: dict[str, Callable[[list[str]], int]] = {
    "ask": ask, "step": step, "answer": answer, "applied": lambda argv: ended(argv, "applied"),
    "found": lambda argv: ended(argv, "found"), "take-board": take_board}

