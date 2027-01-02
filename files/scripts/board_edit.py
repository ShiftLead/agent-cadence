#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/board_edit.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""Write the attention board, the same way for every tool and every session (TD-036, TD-206, TD-263).

    board_edit.py add    [--board PATH] --text TEXT [ledgerboard's add flags] [--no-commit] [--json]
    board_edit.py snooze [--board PATH] --id ID --to YYYY-MM-DD
    board_edit.py due    [--board PATH] --id ID --to YYYY-MM-DD
    board_edit.py done   [--board PATH] --id ID [--why TEXT]
    board_edit.py decide [--board PATH] --id ID --answer TEXT [--by NAME] [--delegate NAME] [--ledger DIR | --board-only]
    board_edit.py reply  [--board PATH] --id ID --text TEXT [--by NAME]
        [--tool NAME] [--session NAME] [--today YYYY-MM-DD] [--no-commit] [--json]
    board_edit.py fmt    [--board PATH]
    board_edit.py list   [--board PATH] [--json]
    board_edit.py show   [--board PATH] [--hidden]

The action comes first. A wrapper (TD-213): every write is ledgerboard's board writer's (``ledgerboard/board.py``,
the vendored ShiftLead/ledgerboard v3.0 — the board is a directory of item files, ``<id>.md``, closed ones under
``archive/<YYYY-MM>/``; the formats and their edits defined once, imported, never re-typed); its flags are
``board.py``'s own, passed through unchanged. What this script adds is git — the clean-files check and the
commit under cadence.md §4.5's fixed message — and three things of the cadence's own: a reply's form press, the
person-session refusal on a decide lift, and ``reply``'s ``--by`` defaulting to the one ``People:`` name.

``--board`` is the board: its directory (``docs/user_attention/``) or the stub beside it
(``docs/user_attention.md``), which name one board. Left out, it is the board at the top of the git work tree the
command is run in, from a subdirectory too: that directory, or the one file where only that is there (TD-490). With
neither there, or outside a git work tree, the command is refused, exit 2, and asks for ``--board``. A write needs a
v3 board; a v2 board file is refused with ``board.py``'s ``not a v3 board: a v2 board (split first: board.py
split)``. ``list`` and ``show`` read either.

add     a new item file, as ledgerboard's ``item_file()`` writes it, its id drawn (or ``--id``); the flags
        are ``board.py``'s (``--kind``, ``--text``, ``--context``, ``--due``, ``--answer`` repeated,
        ``--default`` its 0-based index, ``--lift``, ``--parts``, ``--detail`` a JSON object of the detail
        block's parts, ``--doer`` an act's ``Doer:``, ``--scope`` a decide's ``Scope:``
        (the kind of decision a delegate may answer, v3.4), ``--hide-until``, ``--session``, ``--host``,
        ``--said``/``--decided`` with ``--by``, ``--today``). In a repo whose ledger declares ``Ledgerboard: 4``
        the board holds notes alone: any kind but ``fyi`` is refused, naming ``ledger.py ask``, ``step`` and
        ``new``, which put it on an entry (TD-394). Prints the id it wrote. Committed under
        ``<tool>: append <id> <head> (session <name>)``; it rides the session's own reviewed PR (cadence.md §3.4).
snooze  hides the item until the date (``Hide until:``) and leaves ``Due:``, the real deadline, as it is.
due     moves the item's ``Due:`` date (adds one when it has none).
done    closes the item: its file, with ``Closed: YYYY-MM-DD[ — TEXT]`` (``--why``), moves to
        ``archive/<YYYY-MM>/`` in the same write — closing never deletes (TD-062).
decide  records the person's answer (``Decided:``); an answer that begins with a form's head and its colon
        fills that form (``fill_form()``, TD-254). ``--by`` is who answered, never git's ``user.name``: on a
        board whose ``People:`` names one person it defaults to them. An item whose Context names one entry of
        this repo and its gate (``TD-n decision (<p>)``) is the decide lift: a lifting answer also lifts the gate
        in ``ledger/`` beside the board (or ``--ledger``), item and entry in the one commit, and a closing answer
        archives the item — refused unless the running session is a person's own (``agent_sessions``'
        ``person_session_refusal()``, TD-218). ``--delegate NAME`` (ledgerboard v3.4, TD-292) writes a delegate's
        answer for ``--by`` in the delegated form, ``Decided: <date> by <delegate> for <person> (<scope>) —
        <answer>``, refused unless the item has a ``Scope:`` and the board's ``Delegates:`` grant covers it
        (cadence.md §3.4); the person-session refusal holds for a delegated decide lift too.
reply   appends what the person says back to the item's Log (``- <today>: <by>: <words>``). ``--by`` defaults
        to the one name of the board's ``People:`` line, or of the ledger's (its ``README.md``) where the ledger
        beside the board declares ``Ledgerboard: 4`` (TD-441). A reply decides nothing — except a form's press (TD-254, ShiftLead
        TD-1557): on an open, undecided ``decide`` or ``look`` item (or a ``watch`` carrying the look's *Works* /
        ``Not right:`` pair), TEXT that begins with one of its forms' heads and its colon is that form filled,
        and the edit is the decide, by decide's own road and its own ``--by`` default (``reply_fills_form()``).
fmt     rewrites each open item file into the writers' form and lists the files it kept; commits nothing.
list    the open items: id, due tag and words, or ``--json``.  show: the board for a person.

``--plan`` (every write) prints the write as JSON and makes none.

ledgerboard v3.0 retired, here as in the module: ``--line`` and ``--expect`` (an item is named by ``--id``, as
``list`` and ``nudge_user_attention.py --report --json`` print it), ``archive`` (``done`` archives the item
itself) and ``replay`` (TD-248: there is no single board file left to replay a conflict into; two writes to one
board touch two files, or conflict on the one item both edited). Each is refused by name, exit 2.

Unless ``--no-commit``, the write is committed on its own, the files it changed alone, with the fixed message of
cadence.md §4's tool-made-edit carve-out — ``<tool>: <action> <id> <head>[ to <date> | : <answer>] (session
<name>)`` (ledgerboard's ``subject()``; a reply's words stay on the board, never in the message) — where
``<name>`` is ``--session``, else the item's ``Session``. A file the write changes that has uncommitted changes is
refused before anything is written, since the commit would carry them. The script never pushes: the tool runs it
in a tree of its own at origin's head and lands the commit by a PR it opens and squash-merges at once, titled with
this message (cadence.md §4.5, TD-083) — or, where the forge takes a direct push, pushes it under
``ALLOW_MAIN_PUSH=1``.

Exit, by ledgerboard's one table for its writers (SPEC *The board writer*; TD-215): 0 written (and committed);
1 refused; 2 usage (a bad ``--today``, a ledger that cannot be used, no board found and no
``--board``, a retired flag or command); 4 a write or git failed (the files are restored). It never exits 3, the ledger writer's ``needs``.
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import agent_sessions  # sibling SYNC script: the session adapter — who is running a lift (TD-218)
import ledgerboard as LB  # sibling SYNC package: the board format (ShiftLead/ledgerboard; the vendored tag is tests/ledgerboard.MANIFEST's)
import nudge_user_attention as N  # sibling SYNC script: what a moved repo is (text_moved())
import person_text as PT  # sibling SYNC script: text a person reads, checked at its writer (TD-268)
from ledgerboard import (
    Refused,  # re-exported: tests reach it as board_edit.Refused
)
from ledgerboard import (
    board as LBB,  # sibling SYNC package: the board writer (ShiftLead/ledgerboard v3.0)
)

TOOL = "board_edit"
ACTIONS = ("add", "snooze", "due", "done", "decide", "reply", "fmt", "list", "show")  # board.py's, as they are
WRITES = ("add", *LBB.EDITS)  # the writes this script commits (fmt's caller names its commit)
RETIRED = {
    "archive": "ledgerboard v3.0 retired `archive`: `done` moves the item's file into archive/ itself",
    "replay": "ledgerboard v3.0 retired `replay` (TD-248): the board is a directory of item files, so there is no "
              "single file to replay a conflict into — keep both sides' item files",
}
RETIRED_FLAGS = ("--line", "--expect")
BOARD_HELP = (f"the board: its directory, or the stub beside it (list and show: a one-file board too). Default: "
              f"{LB.BOARD_DIR}/ at the top of the git work tree you are in, or {LB.BOARD_V2_PATH} where only that is there")


def _git(root: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(["git", "-C", str(root), *args], capture_output=True, text=True, timeout=30, check=False)


def _root(board: Path) -> Path:
    here = board if board.is_dir() else board.parent
    r = _git(here, "rev-parse", "--show-toplevel")
    if r.returncode != 0:
        raise Refused(f"{board} is not in a git work tree (pass --no-commit to write only)")
    return Path(r.stdout.strip())


def _default_board() -> Path:
    """The board of an action given no ``--board`` (TD-490): the one at the top of the work tree this is run in, and
    nothing else's: no environment variable is read, and there is no fall back to the current directory, since this
    writes. Refused where git finds no work tree, or there is no board in it. An empty directory is no board: git keeps
    none, so one beside a one-file board is a leftover."""
    # with GIT_DIR set, git calls the current directory the top, whatever it is
    env = {k: v for k, v in os.environ.items() if k not in ("GIT_DIR", "GIT_WORK_TREE")}
    try:
        r = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True, timeout=30,
                           check=False, env=env)
        top, why = r.stdout.rstrip("\n") if r.returncode == 0 else "", r.stderr.strip()
    except (OSError, subprocess.SubprocessError) as e:
        top, why = "", str(e)
    if not top:
        raise Refused(f"git finds no work tree here to look for the board in: name the board with --board ({why})")
    board, one_file = Path(top, LB.BOARD_DIR), Path(top, LB.BOARD_V2_PATH)
    if board.is_dir() and any(board.iterdir()):
        return board
    if one_file.is_file():
        return one_file
    raise Refused(f"no board at {board}/ or {one_file}: name the board with --board")


def _clean(root: Path, paths: list[str]) -> None:
    r = _git(root, "status", "--porcelain", "--", *paths)
    if r.returncode != 0 or r.stdout.strip():
        raise Refused(f"{', '.join(paths)} has uncommitted changes; the commit would carry "
                      "them — commit or discard them first")


def _commit(root: Path, plan: LBB.Plan, subject: str) -> str | None:
    """Make the plan's writes (a removal among them) and commit those files alone under ``subject``; the short
    sha, or None with every file put back as it was (a file the plan created is removed) when git fails."""
    olds = {p: (Path(p).read_bytes() if Path(p).exists() else None) for p in plan.changes}
    LBB.apply(plan)
    paths = list(plan.changes)
    r = _git(root, "add", "-A", "--", *paths)
    if r.returncode == 0:
        r = _git(root, "commit", "-q", "-m", subject, "--", *paths)
    if r.returncode != 0:
        _git(root, "reset", "-q", "--", *paths)
        for p, old in olds.items():
            if old is None:
                Path(p).unlink(missing_ok=True)
            else:
                Path(p).parent.mkdir(parents=True, exist_ok=True)
                Path(p).write_bytes(old)
        print(f"board_edit: git commit failed, files restored: {r.stderr.strip()}", file=sys.stderr)
        return None
    return _git(root, "rev-parse", "--short", "HEAD").stdout.strip()


def reply_fills_form(item: LB.BoardItem | None, text: str) -> str | None:
    """The filled form a reply's ``text`` presses on ``item``, or None when it is a reply (TD-254, ShiftLead
    TD-1557 §4.4 *A Reply that fills a form decides*). On an open, undecided ``decide`` or ``look`` item, or a
    ``watch`` carrying the look's pair (*Works* and a ``Not right:`` form), words that begin with one of the
    item's forms' heads and its colon (any case) are that form's press, filled by ledgerboard's ``fill_form()``;
    an empty fill raises its ``Refused`` (*<head> needs its words*) and never falls back to a reply."""
    if item is None or item.decided is not None or not any(LB.is_form(a) for a in item.answers):
        return None
    pair = (len(item.answers) == 2 and item.answers[0].lower() == "works"
            and LB.is_not_right_form(item.answers[1]))
    if item.kind not in ("decide", "look") and not (item.kind == "watch" and pair):
        return None
    return LB.fill_form(text, item.answers)


def person_text_refused(a: argparse.Namespace) -> bool:
    """TD-268: an ``add`` of a ``decide`` or ``act`` line is held to the person-text rules (``person_text.py``):
    every problem printed, True when one refuses the write (rules 1–3; rule 4 warns)."""
    if a.action != "add" or a.kind not in ("decide", "act"):
        return False
    try:
        detail = json.loads(a.detail) if a.detail else None
    except ValueError:
        detail = None  # the writer refuses a detail that is not JSON, in its own words
    try:
        people = [n for n in LB.board_people(LBB.load_v3(a.board)) or [] if n.strip()]
    except (OSError, ValueError, Refused):
        people = []  # a board the writer refuses says so itself, below
    problems = PT.board_problems(a.kind, a.text or "", a.answer, detail if isinstance(detail, dict) else None, people)
    return PT.report("board_edit", f"the {a.kind} line", problems)


def _decide_help() -> str:
    """The help's last part: all that ``add --kind decide`` refuses a line for lacking, so a session reads it once
    and not one refusal at a time (TD-348). The word limit and the detail's parts are ledgerboard's own names."""
    *parts, last = LB.DECIDE_NEEDS
    return f"""add --kind decide needs all of these, and is refused without any one:
  --text      one plain question of at most {LB.SENTENCE_WORDS} words, ending in ?, with no code in it
  --due       YYYY-MM-DD
  --answer    two or more, each saying who acts (I'll…, you…, a session…) and none
              carrying ' (default)'; write each as '<label> — <consequence>'
  --detail    a JSON object with at least {', '.join(parts)} and {last}
In a repo whose ledger declares Ledgerboard: 4, add takes --kind fyi alone, with no --due: a question
or a step for the person is on its ledger entry, by ledger.py ask, step or new.

--board may be left out, as for every action: it is then the board of the git work tree you are in,
{LB.BOARD_DIR}/ at its top.

--default N is optional: the 0-based index of the answer you recommend; it writes the
' (default)' mark. A form (Hold: <note>) is refused as the default: put it first, leave --default out,
and open the detail's recommended with its name. The rules for the text are cadence.md §3.3 and §3.5.

add --kind act: --text opens with the task in bold, **<the task>**, one plain sentence, then the
rest; it takes no --answer. --doer goes on an act alone.

What refuses and what only warns, in a decide or an act (cadence.md §3.3.1): a bold run after a
decide's opening question is refused, `**Title** — question?` among them. Code in the text after
the opening, or in the detail's context, caveats, recommended or otherwise, only warns. --context
names a gate and is not checked. Every problem is listed at once.

A form (cadence.md §3.5.5) is an offered answer `<head>:` or `<head>: <…>`. decide with words that
begin with its head and colon, in any case, writes `<head>: <words>`; the form as written, or its
head alone, is refused. A reply that begins so fills the form, and is the decide, on an open,
undecided decide or look, or a watch with the look's pair; any other words are a reply."""


def _parse(argv: list[str]) -> argparse.Namespace:
    ap = LBB.parser()
    ap.prog = "board_edit.py"
    ap.description = (__doc__ or "").split("\n", 1)[0]
    ap.epilog = _decide_help()
    ap.formatter_class = argparse.RawDescriptionHelpFormatter  # the epilog's lines as written
    ap.add_argument("--no-commit", action="store_true", help="a write: write the files only")
    next(o for o in ap._actions if o.dest == "board").help = BOARD_HELP  # board.py's own text names no default
    ap.set_defaults(tool=TOOL)
    a = ap.parse_args(argv)
    if a.action not in ACTIONS:
        ap.error(f"{a.action}: board_edit.py's commands are {', '.join(ACTIONS)} (`{a.action}` is board.py's: "
                 "run ledgerboard/board.py for it)")
    if a.action == "show" and (a.json or a.plan):
        ap.error("show prints the board as text: it takes no --json or --plan")
    defaults = {**LBB.DEFAULTS, "tool": TOOL}
    given = {k for k, v in vars(a).items()
             if k not in ("action", "plan", "json", "no_commit") and v is not None and v != defaults.get(k)}
    extra = sorted(given - LBB.TAKES[a.action])
    if a.no_commit and a.action not in WRITES:
        extra.append("no_commit")
    if extra:
        ap.error(f"{a.action} does not take {', '.join('--' + e.replace('_', '-') for e in extra)}")
    if a.board is None:
        try:
            a.board = str(_default_board())
        except Refused as e:
            ap.error(f"{a.action}: {e}")
    needs = [o for o in LBB.NEEDS_OPT[a.action] if not (a.action == "reply" and o == "by")]  # by: the People: default
    missing = [o for o in needs if getattr(a, o) in (None, [])]
    if missing:
        ap.error(f"{a.action} needs {', '.join('--' + o for o in missing)}")
    return a


def moved_ledger(board: str) -> tuple[str, str] | None:
    """The README.md (path, text) of the ledger beside ``board`` where it declares ``Ledgerboard: 4``, a moved repo's
    (TD-394); None in any other repo, or with no ledger there. Refused when it is there and cannot be read."""
    ledger = LBB._ledger_beside(board)
    if ledger is None:
        return None
    readme = str(Path(ledger) / LB.LEDGER_README)
    text = LBB.read(readme, missing_ok=True)
    return (readme, text) if N.text_moved(text) else None


def who_replies(board: LB.Board, path: str) -> str:
    """Who says a reply given no ``--by``: the one name the ``People:`` line lists, the ledger's in a moved repo
    (TD-441), where the board need have none, and the board's in any other. Refused, naming the file, when that line is
    missing, faulted or lists several."""
    moved = moved_ledger(path)
    if moved is None:
        return LBB.who_answered(board, None)
    readme, text = moved
    people = LB.ledger_people(text)
    if people is None:
        raise Refused(f"{readme} has no People: line")
    bad = [why for why in LB._ledger_line_problems(text) if why.startswith("people:")]
    if bad:
        raise Refused(f"the People: line of {readme} is not one the writers read: {'; '.join(bad)}")
    if len(people) != 1:
        raise Refused(f"the People: line of {readme} lists {', '.join(people)}")
    return people[0]


def _retired(argv: list[str]) -> str | None:
    """What to do in place of a retired action or flag `argv` uses, or None."""
    if argv and argv[0] in RETIRED:
        return RETIRED[argv[0]]
    old = sorted({f for f in RETIRED_FLAGS for x in argv if x == f or x.startswith(f + "=")})
    if not old:
        return None
    return (f"{' and '.join(old)} retired with ledgerboard v3.0: name the item by --id (cadence.md §3.4), as "
            "`board_edit.py list` or `nudge_user_attention.py --report --json` prints it")


def _list(a: argparse.Namespace) -> int:
    got = LBB.items(a.board, a.today)
    if a.json:
        print(json.dumps({"action": "list", "items": got}, ensure_ascii=False, default=str))
    else:
        for r in got:
            print(f"{r['id'] or '-'}\t{r['due_tag'] or '-'}\t{r['text']}")
    return 0


def _show(a: argparse.Namespace) -> int:
    sys.stdout.write(LBB.show(a.board, a.today, a.hidden))
    return 0


def _settle_reply(a: argparse.Namespace) -> None:
    """Make a reply that fills a form the decide it is, and give any other one the board's one name where --by is missing."""
    board = LBB.load_v3(a.board)
    item = next((it for it in board.items if it.id == a.id), None)
    filled = reply_fills_form(item, a.text)
    if filled is not None:  # a form's press: the decide, never a reply (TD-254)
        a.action, a.answer, a.text = "decide", [filled], None
        print(f"board_edit: the reply fills the form {filled.split(':', 1)[0]}: — decided, not replied",
              file=sys.stderr)
    elif not (a.by or "").strip():  # a press takes the decide's own default, the board's one name
        try:
            a.by = who_replies(board, a.board)
        except Refused as e:
            raise Refused(f"reply needs --by, who says it ({e})") from None


def _plan(a: argparse.Namespace) -> tuple[Path | None, LBB.Plan]:
    """The write `a` asks for, planned and not made, and the repo to commit it in (None: the caller commits). Raises Refused."""
    if a.action == "reply":
        _settle_reply(a)
    if a.action == "add":   # a moved repo's board holds notes alone (TD-394): said before the words are judged
        LBB._notes_alone(a.ledger or LBB._ledger_beside(a.board), a.kind, a.due, a.said, a.decided)
    if person_text_refused(a):
        raise Refused("text a person reads breaks the rules above, so nothing was written — a decide's opening "
                      "is one plain question, an act opens with its task in bold, an answer says who acts "
                      "(cadence.md §3.3.1, §3.5)")
    root = _root(Path(a.board)) if a.action in WRITES and not (a.no_commit or a.plan) else None
    plan = LBB.build(a)
    if a.action == "decide" and plan.info.get("entries"):   # the two-file decide lift (TD-218)
        why = agent_sessions.person_session_refusal()
        if why:
            raise Refused(f"the answer lifts {', '.join(plan.info['entries'])}: {why} (a decide records the "
                          "person's words; where they are already on origin's board, `ledger.py set TD-n "
                          "--blocked-by … --by <person> --answer <label>` applies them, TD-260; in a repo at "
                          "Ledgerboard: 4 the person answers on the entry, `ledger.py answer`)")
    if root is not None and plan.changes:
        _clean(root, list(plan.changes))
    return root, plan


def _say_refused(a: argparse.Namespace, e: Refused) -> int:
    from ledgerboard import (
        ledger as LBL,  # loaded here, as board.py does: the ledger writer imports it
    )
    if a.json or a.plan:
        print(json.dumps({"action": a.action, "refused": str(e)}, ensure_ascii=False))
    print(f"board_edit: refused: {e}", file=sys.stderr)
    return 2 if isinstance(e, (LBB.BadToday, LBL.Unusable)) else 1


def _fmt(a: argparse.Namespace, plan: LBB.Plan) -> int:
    try:
        LBB.apply(plan)
    except OSError as e:
        print(f"board_edit: cannot write {a.board}: {e}", file=sys.stderr)
        return 4
    for r in plan.info["refused"]:
        print(f"board_edit: fmt: {r['id']} kept as it is: {r['why']}", file=sys.stderr)
    fixed = plan.info["fixed"]
    print(f"board_edit: fmt rewrote {len(fixed)} item(s){': ' + ', '.join(fixed) if fixed else ''}, "
          f"kept {len(plan.info['refused'])} (not committed: commit it in your PR)")
    return 0


def _write(a: argparse.Namespace, root: Path | None, plan: LBB.Plan) -> int:
    """Make the planned write, committed in `root` where there is one, and say what was done."""
    if not plan.changes:  # nothing to write (a --board-only lift left open)
        if a.json:
            print(json.dumps({"action": plan.action, "subject": None, "paths": [], **plan.info}, ensure_ascii=False))
        return 0
    sha = None
    try:
        if root is None or plan.subject is None:   # a write with no subject is the caller's to commit
            LBB.apply(plan)
        else:
            sha = _commit(root, plan, plan.subject)
            if sha is None:
                return 4
    except OSError as e:
        print(f"board_edit: cannot write: {e}", file=sys.stderr)
        return 4
    done = f"{plan.action} {plan.info.get('id')}" + (f" to {a.to}" if a.action in ("snooze", "due") else "")
    if a.json:
        print(json.dumps({"action": plan.action, "subject": plan.subject, "paths": list(plan.changes),
                          "commit": sha, **plan.info}, ensure_ascii=False))
    elif sha is None:
        print(f"board_edit: {done} (not committed)")
    else:
        print(f"board_edit: {done} — committed {sha}: {plan.subject} (not pushed; "
              "cadence.md §4.5: land it by its own PR, or push with ALLOW_MAIN_PUSH=1)")
    return 0


def main(argv: list[str] | None = None) -> int:
    argv = list(sys.argv[1:] if argv is None else argv)
    gone = _retired(argv)
    if gone:
        print(f"board_edit: {gone}", file=sys.stderr)
        return 2
    a = _parse(argv)
    a.board = str(Path(a.board).resolve())
    try:
        if a.action in ("list", "show"):
            return _list(a) if a.action == "list" else _show(a)
        root, plan = _plan(a)
    except Refused as e:
        return _say_refused(a, e)
    for w in plan.warn:
        print(f"board_edit: {w}", file=sys.stderr)
    if a.plan:
        print(json.dumps(plan.as_json(), ensure_ascii=False))
        return 0
    for n in plan.info.get("item_notes", []):
        print(f"{n['id']}: ℹ {n['note']}", file=sys.stderr)
    return _fmt(a, plan) if a.action == "fmt" else _write(a, root, plan)


if __name__ == "__main__":
    sys.exit(main())
