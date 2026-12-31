#!/usr/bin/env bash
# TD-395: the cadence check in a moved repo, one whose ledger declares `Ledgerboard: 4` at the PR's base, so that what
# needs the person is on its entries and no board item stands beside it: the `gates` row, the review row's
# `person-write` carve-out (check_cadence.py row_person_write_pr), the `person`, `reach` and `board` rows, and the PR that
# moves a repo, with what the default branch has gained since it was made (TD-452), and what is unreadable beside what is
# not there (TD-453, TD-471). Every write is made by ledgerboard's own planners, then landed as a commit the rows read.
# The verdicts' own cases are ledgerboard's fixtures (test_ledgerboard_fixtures.sh); a repo that has not moved is
# test_gates_row.sh's, test_lift_pr.sh's, test_board_delegates.sh's and test_reach_row.sh's.
# Offline: temp git repos, a stub forge, a temp HOME; dates derive from the run date (TD-24).
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
export TZ=UTC PYTHONDONTWRITEBYTECODE=1
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset SHIFTLEAD_SESSION CADENCE_REPO_ROOT CADENCE_FORGE

python3 - "$DC/files/scripts" "$TMP" <<'PY'
import datetime as dt
import itertools
import json
import os
import re
import subprocess
import sys

scripts, tmp = sys.argv[1:]
sys.path.insert(0, scripts)
import check_cadence as C
import ledgerboard as LB
from ledgerboard import ledger as LBL

NOW = dt.datetime.now(dt.timezone.utc)
TODAY, AGO = NOW.date().isoformat(), (NOW.date() - dt.timedelta(days=5)).isoformat()
OLD = (NOW.date() - dt.timedelta(days=40)).isoformat()
passed = failed = 0


def check(what, good, got=""):
    global passed, failed
    passed, failed = passed + bool(good), failed + (not good)
    print(f"{'PASS' if good else 'FAIL'}: {what}" + ("" if good else f": {got}"))


class Stub:
    cli, name = "gh", "github"
    commits = 1

    def comments(self, _n):
        return []

    def pr_commits(self, _pr):
        return self.commits


C.FORGE = Stub()


def git(*args, cwd=None):
    r = subprocess.run(["git", *args], cwd=cwd or os.getcwd(), capture_output=True, text=True, check=False)
    assert r.returncode == 0, (args, r.stderr)
    return r.stdout.strip()


def put(changes):
    for path, text in changes.items():
        if text is None:
            os.remove(path)
            continue
        if os.path.dirname(path):
            os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(text if isinstance(text, bytes) else text.encode())


def repo(name, files):
    """A repo whose origin/main holds ``files``; the process then works in it."""
    root = os.path.join(tmp, name)
    git("init", "-q", "-b", "main", root, cwd=tmp)
    os.chdir(root)
    git("remote", "add", "origin", f"https://github.com/o/{name}.git")
    put(files)
    publish("base")
    C._FETCHED, C._UNFETCHED = {root}, {}


def publish(subject):
    git("add", "-A")
    git("commit", "-qm", subject)
    git("update-ref", "refs/remotes/origin/main", "HEAD")


def fresh():
    git("checkout", "-q", "-f", "--detach", "origin/main")
    git("clean", "-fdq")


def pr(*writes, title="TD-001: work", state="open", subject=None, **more):
    """The PR whose commits are ``writes``, each a planner's result or a {path: text}, on origin/main."""
    fresh()
    for w in writes:
        put(w.changes if isinstance(w, LBL.Plan) else w)
    return commit(title, state, subject, **more)


def commit(title, state="open", subject=None, **more):
    git("add", "-A")
    git("commit", "-q", "--allow-empty", "-m", subject or title)
    sha = git("rev-parse", "HEAD")
    files = git("diff", "--name-only", "origin/main", sha).splitlines()
    iso = NOW.isoformat()
    return {"number": 5, "ref": "#5", "url": "u", "state": state, "head_sha": sha, "merge_sha": sha, "files": files,
            "title": title, "created_at": iso, "merged_at": iso if state == "merged" else None, **more}


def board(action, path, *opts):
    return subprocess.run([sys.executable, "-m", "ledgerboard.board", action, "--board", path, "--session", "s", *opts],
                          capture_output=True, text=True, env={**os.environ, "PYTHONPATH": scripts}, check=False)


def rowed(row, p):
    fn = {"gates": C.row_gates, "review": C.board_edit_or_review, "person": C.row_person, "reach": C.row_reach,
          "board": C.row_board}[row]
    return fn(p, os.getcwd())


def expect(what, row, p, status, *words):
    got = rowed(row, p)
    check(what, got["status"] == status and all(w in got["detail"] for w in words), f"{got['status']} {got['detail']}")


def led():
    fresh()
    return LBL.Ledger.open("docs/ledger")


def entry(tid, blocked="", body="", *, log=(), extra="", title="A fixture"):
    head = (f"## {tid}: {title}\n\n**Priority:** Low\n**Type:** debt\n**Added:** {OLD}\n**Owner:** grinder\n**Kind:** build\n"
            f"**Status:** Open\n" + (f"**Blocked by:** {blocked}\n" if blocked else "") + extra)
    text = f"{head}\n**Why:** It is wanted.\n\n**Fix:** Do the work.\n\n**Done when:** It is done.\n" + (f"\n{body}\n" if body else "")
    return text + ("\n**Log:**\n" + "".join(f"- {x}\n" for x in log) if log else "")


def at(tid):
    return f"docs/ledger/{tid}.md"


def read(path):
    fresh()
    with open(path) as f:
        return f.read()


D, S = "decision (Pat)", "step (Pat)"
ASK = ("**Ask:** Shall we warm the cache?\n\n{covers}**Lifts:** Yes\n\n"
       "**Answers:** Yes — I'll say so and a session builds it | No — a session closes it")
Q = ASK.format(covers="")
FILE = Q + "\n"


def covers(*ids):
    return ASK.format(covers=f"**Covers:** {', '.join(ids)}\n\n")


ADDED = f"{AGO}: gate added: {D}"


def said(words, gate=D):
    return (f"{AGO}: gate added: {gate}", f"{AGO}: answered: {gate} — by Pat; answer \"{words}\"")


LOOK = "**Last step:** Look at the page.\n\n**Lifts:** Works\n\n**Answers:** Works | Not right: <what>"
FIELDS = "Fields: Owner = person | grinder | designer; Kind = build | live-check | design-first\n"
README = ("# Ledger\n\nLedgerboard: 4\n" + FIELDS + "People: Pat, Robin\nDelegates: lead for Pat (wording)\n"
          "Live ref: o/live@promote/live\n\nWords.\n")
part = "**Part of:** {}\n".format
ASIDE = itertools.count()
BOARD_README = "# Board\n\nLedgerboard: 3\n\nWords.\n"


def item(kind, **kw):
    """An item as `add` writes it on a board with no moved ledger beside it, which refuses all but a note."""
    aside = os.path.join(tmp, f"aside{next(ASIDE)}")
    put({f"{aside}/README.md": BOARD_README})
    r = board("add", aside, "--host", "h", "--kind", kind, *[x for k, v in kw.items() for x in (f"--{k}", v)])
    new = [n for n in os.listdir(aside) if n != "README.md"]
    assert r.returncode == 0 and len(new) == 1, (r.stderr, new)
    with open(f"{aside}/{new[0]}", encoding="utf-8") as f:
        return {f"docs/user_attention/{new[0]}": f.read()}


OLD_NOTE = item("fyi", text="The cache was cold", today=OLD)
EVENT = "event (landed)"
BASE = {
    **OLD_NOTE,
    "docs/ledger/README.md": README,
    at("TD-001"): entry("TD-001"),
    at("TD-002"): entry("TD-002", D, Q, log=[ADDED]),
    at("TD-003"): entry("TD-003", D, Q, log=said("No")),
    at("TD-004"): entry("TD-004", D, Q, log=said("Not clear")),
    at("TD-005"): entry("TD-005", S, "**Step:** Turn the key.", log=[f"{AGO}: gate added: {S}"]),
    at("TD-006"): entry("TD-006", S, LOOK, log=[f"{AGO}: gate added: {S}"]),
    at("TD-007"): entry("TD-007", S, "**Last step:** Turn the other key.", log=[f"{AGO}: gate added: {S}"]),
    at("TD-010"): entry("TD-010", D, covers("TD-011", "TD-012"), log=said("No")),
    at("TD-011"): entry("TD-011", D, extra=part("TD-010"), log=[ADDED]),
    at("TD-012"): entry("TD-012", D, extra=part("TD-010"), log=[ADDED]),
    at("TD-013"): entry("TD-013", D, covers("TD-014"), log=[ADDED]),
    at("TD-014"): entry("TD-014", D, extra=part("TD-013"), log=[ADDED]),
    at("TD-015"): entry("TD-015", D, covers("TD-016"), log=said("Not clear")),
    at("TD-016"): entry("TD-016", D, extra=part("TD-015"), log=[ADDED]),
    at("TD-017"): entry("TD-017", "decision (Kim)", Q, log=[f"{AGO}: gate added: decision (Kim)"]),
    at("TD-018"): entry("TD-018", D, Q, extra="**Scope:** wording\n", log=[ADDED]),
    at("TD-019"): entry("TD-019", D, Q, extra="**Scope:** spending\n", log=[ADDED]),
    at("TD-020"): entry("TD-020", extra=part("TD-002")),
    at("TD-021"): entry("TD-021", D, Q, extra=part("TD-003"), log=[ADDED]),
    at("TD-022"): entry("TD-022", "until " + AGO, log=[f"{OLD}: gate added: until {AGO}"]),
    at("TD-023"): entry("TD-023", "TD-007").replace("**Kind:** build", "**Kind:** live-check"),
    at("TD-024"): entry("TD-024", D, Q, log=said("No")),
    at("TD-025"): entry("TD-025", EVENT, "**Event (landed):** the PR lands.\ncheck: pr-merged o/oth#3", log=[f"{OLD}: gate added: {EVENT}"]),
    at("TD-026"): entry("TD-026", "decision (Kim)", title="A gate with no sentence"),
    f"docs/ledger/unnumbered/{AGO}-0123abcd.md": entry("X").replace("## X: ", "## "),
    "docs/user_attention/README.md": BOARD_README,
    "docs/note.md": "a note\n",
    "src.txt": "code\n",
    "pic.bin": b"\xff\xfe\x00",
    "crlf.txt": "one\r\ntwo\r\n",
    "docs/crlf.md": "one\r\ntwo\r\n",
    "docs/odd.md": b"odd \xff\n",
}
repo("moved", BASE)
plan = LBL.plan_fmt(led())
check("the fixture entries are in the writers' form", not plan.changes, sorted(plan.changes))
OTHER = {"src.txt": "more code\n"}


def ask(tid, question, **kw):
    return LBL.plan_ask(led(), tid, question, person="Pat", **kw)


def edited(tid, *swaps, log=()):
    """Entry ``tid`` with text swapped and Log lines added by hand."""
    text = read(at(tid))
    for a, b in swaps:
        assert a in text, (tid, a)
        text = text.replace(a, b, 1)
    for line in log:
        text += ("" if "**Log:**" in text else "\n**Log:**\n") + f"- {TODAY}: {line}\n"
    return {at(tid): text}


OFF = (f"**Blocked by:** {D}\n", "")
OFF_STEP = (f"**Blocked by:** {S}\n", "")
ON = ("**Status:** Open\n", f"**Status:** Open\n**Blocked by:** {D}\n")

# --- 1. the gates row: a covered part
cover = ask("TD-002", covers("TD-020") + "\n", session="s")
expect("a covered part's gate added with no sentence passes", "gates", pr(cover), "pass", "every person's gate removed is accounted for")
check("the row's pass line names no board", "board" not in rowed("gates", pr(cover))["detail"])
bare = edited("TD-020", ON, log=[f"gate added: {D}"])
expect("refused where no Covers at the head names it", "gates", pr(bare), "fail", f"TD-020 gains {D} with no sentence",
       "`ledger.py ask TD-020 --file <the question>`")
applied = LBL.plan_applied(led(), "TD-010", "it is closed", "s")
expect("covered parts let go as gate applied, on an answer the base held", "gates", pr(applied), "pass")


def let_go(tid, top):
    return edited(tid, OFF, log=[f"gate applied: {D} — by s; covered by {top}; it is over"])


expect("refused where no answer stood", "gates", pr(let_go("TD-014", "TD-013"), edited("TD-013", OFF, log=[f"gate applied: {D} — by s; x"])),
       "fail", "TD-014 drops", "no answer of the person's stood on TD-013's")
expect("refused where the answer was Not clear", "gates", pr(let_go("TD-016", "TD-015")), "fail", "no answer of the person's stood on TD-015's")
expect("refused while the covering question stands unchanged", "gates", pr(let_go("TD-011", "TD-010")), "fail",
       "TD-010's question still stands and was not asked again without it")
late = {**edited("TD-003", ("**Lifts:** Yes", "**Covers:** TD-021\n\n**Lifts:** Yes")), **let_go("TD-021", "TD-003")}
expect("refused where the Covers came in the same pull request", "gates", pr(late), "fail", "TD-021 takes", "no answer of the person's stood on it")

# --- 2. a gate gone
expect("a plain step found done passes", "gates", pr(LBL.plan_found(led(), "TD-005", "the key is turned, read in the log", "s")), "pass")
FOUND = "gate found done: {} — by s; it was done"
expect("found done is refused on a decision", "gates", pr(edited("TD-002", OFF, log=[FOUND.format(D)])), "fail", f"TD-002 drops {D}")
expect("found done is refused on a look", "gates", pr(edited("TD-006", OFF_STEP, log=[FOUND.format(S)])), "fail", "this is a look")
expect("found done is refused with no why", "gates", pr(edited("TD-005", OFF_STEP, log=[f"gate found done: {S} — by s"])), "fail", "TD-005 drops")
expect("applied is refused on Not clear", "gates", pr(edited("TD-004", OFF, log=[f"gate applied: {D} — by s; x"])), "fail", "answers nothing")
shut = read(at("TD-002")).replace("**Status:** Open", f"**Status:** Resolved {TODAY}").replace("**Log:**", f"**Resolved:** {TODAY} — over\n\n**Log:**")
gone = {at("TD-002"): None, "docs/ledger/archive/TD-002.md": shut + f"- {TODAY}: archived: Resolved — over\n"}
expect("an entry archived with a person's gate and no line, answer or press is refused", "gates", pr(gone), "fail", f"TD-002 is archived with {D}")
expect("the same merged is a ⚠", "gates", pr(gone, state="merged"), "pass", "⚠ TD-002 is archived with")
expect("a gate moved off a person People: no longer lists passes", "gates", pr(ask("TD-017", FILE, session="s")), "pass")

# --- 2b. an answer written and ended in one pull request (TD-513): refused, with the cure, and the cure followed
def answer(tid, words):
    return LBL.plan_answer(led(), tid, words, "Pat")


def then(first, plan, *args):
    """The plan made over what ``first`` leaves."""
    return plan(led().overlay(first.changes), *args)


def cured(what, p, *tids, words=()):
    """The gates row fails ``p`` with ``words``, and with the cure once for each of ``tids`` and for no other entry."""
    got = rowed("gates", p)
    named = re.findall(r"answer on (TD-\d+) is new in this pull request, which also ends it: land the answer first, in a pull request "
                       r"of its own, unless it has landed since, then merge the default branch into this one, keeping this branch's side of the conflict in "
                       r"(TD-\d+)'s file \(cadence\.md §3\.5\.8\)", got["detail"])
    check(what, got["status"] == "fail" and named == [(t, t) for t in tids] and all(w in got["detail"] for w in words), got)


no2, no18, no13, no6 = answer("TD-002", "No"), answer("TD-018", "No"), answer("TD-013", "No"), answer("TD-006", "Not right: it is blue")
check("a No lifts nothing", f"**Blocked by:** {D}" in no2.changes[at("TD-002")], no2.changes)
by_applied = then(no2, LBL.plan_applied, "TD-002", "it is closed", "s")
by_archive = then(no18, LBL.plan_archive, "TD-018", "Pat said No")
by_cover = then(no13, LBL.plan_applied, "TD-013", "it is closed", "s")
cured("applied on an answer of the same pull request fails with the cure", pr(no2, by_applied), "TD-002", words=["takes decision (Pat) off as gate applied"])
cured("so does archive", pr(no18, by_archive), "TD-018", words=["is archived with decision (Pat)"])
cured("a covered part too, the cure once and naming the entry that has the answer", pr(no13, by_cover), "TD-013", words=["TD-013 takes", "TD-014 drops"])
cured("and a look", pr(no6, then(no6, LBL.plan_applied, "TD-006", "filed as TD-001", "s")), "TD-006")
again = answer("TD-004", "No")
cured("and an answer given where the base's was Not clear", pr(again, then(again, LBL.plan_applied, "TD-004", "it is closed", "s")), "TD-004")
got = rowed("gates", pr(no2, by_applied, state="merged"))
check("merged, there is nothing left to cure", got["status"] == "pass" and "land the answer" not in got["detail"], got)
APPLIED = f"gate applied: {D} — by s; x"
cured("no cure where no answer stands", pr(edited("TD-002", OFF, log=[APPLIED])))
cured("nor for an archive with none", pr(gone))
NOT_CLEAR = f'answered: {D} — by Pat; answer "Not clear"'
cured("nor where the answer is Not clear", pr(edited("TD-002", OFF, log=[NOT_CLEAR, APPLIED])))
cured("nor where the base's is", pr(edited("TD-004", OFF, log=[APPLIED])))
cured("nor where the gate was taken off by hand, the answer beside it",
      pr({at("TD-002"): no2.changes[at("TD-002")].replace(*OFF)}), words=["TD-002 drops"])
by_hand = {**no13.changes, at("TD-013"): no13.changes[at("TD-013")].replace(*OFF), **let_go("TD-014", "TD-013")}
cured("nor for a part, where the covering gate was", pr(by_hand), words=["TD-014 drops"])
cured("nor where the covering question still stands", pr({**no13.changes, **let_go("TD-014", "TD-013")}), words=["TD-014 drops"])

stepped = LBL.plan_step(led().overlay(no2.changes), "TD-002", "Turn the key.", person="Pat", session="s")
cured("a step put in the answered question's place gets the cure too", pr(no2, stepped), "TD-002")
p13 = pr(no13, by_cover)
trees = [C._DocsTree(os.getcwd(), x) for x in ("origin/main", p13["head_sha"])]
part_flag = [t for _, t in LB.tripwire(*trees, "x", "o/moved") if t.startswith("TD-014 ")]
check("a covered part's refusal alone gives the cure of the entry that covers it",
      len(part_flag) == 1 and [c.split(" is new")[0] for c in C.answered_here(*trees, part_flag)] == ["the person's answer on TD-013"], part_flag)
was = git("rev-parse", "origin/main")
fresh()
put({"docs/ledger/README.md": README.replace("Live ref:", "Not answers: Say that again\nLive ref:")})
publish("a text that answers nothing")
cured("nor where the answer is one the ledger's Not answers: declares",
      pr(edited("TD-002", OFF, log=[f'answered: {D} — by Pat; answer "Say that again"', APPLIED])))
git("update-ref", "refs/remotes/origin/main", was)


def follow(what, answer_, end, path):
    """The cure as the row words it: the answer landed alone, the default branch merged in, this branch's side kept."""
    was = git("rev-parse", "origin/main")
    fresh()
    put(answer_.changes)
    commit("the answer")
    put(end.changes)
    work = commit("the work")["head_sha"]
    fresh()
    put(answer_.changes)
    publish("the answer, landed (#4)")
    git("checkout", "-q", "--detach", work)
    r = subprocess.run(["git", "merge", "-q", "origin/main"], capture_output=True, text=True, check=False)
    check(f"{what}: the merge conflicts in the entry's file alone",
          r.returncode == 1 and {os.path.basename(x) for x in git("diff", "--name-only", "--diff-filter=U").splitlines()} == {os.path.basename(path)},
          r.stdout + r.stderr)
    for p_, text in end.changes.items():   # this branch's side
        if text is not None:
            put({p_: text})
        elif os.path.exists(p_):
            os.remove(p_)
    expect(f"{what}: the cure followed, the row passes", "gates", commit("merge the default branch"), "pass")
    git("update-ref", "refs/remotes/origin/main", was)


follow("applied", no2, by_applied, at("TD-002"))
follow("archive", no18, by_archive, "docs/ledger/archive/TD-018.md")
follow("a covered part", no13, by_cover, at("TD-013"))

# --- 3. a gate added
expect("a decision with no sentence is refused", "gates", pr(edited("TD-001", ON, log=[f"gate added: {D}"])), "fail", "with no sentence")
question = ("**Done when:** It is done.\n", f"**Done when:** It is done.\n\n{Q}\n")
nolift = (question[0], question[1].replace("**Lifts:** Yes\n\n", "").replace("Yes — ", "Maybe — "))
expect("a decision with no answer that lifts is refused", "gates", pr(edited("TD-001", ON, nolift, log=[f"gate added: {D}"])), "fail", "no answer that lifts")
kim = [(a, b.replace("Pat", "Kim")) for a, b in (ON,)]
expect("a decision for a person People: does not name is refused", "gates", pr(edited("TD-001", *kim, question, log=["gate added: decision (Kim)"])),
       "fail", "does not list Kim")
expect("a step with no sentence is refused, naming its command", "gates", pr(edited("TD-001", (ON[0], ON[1].replace(D, S)))), "fail",
       '`ledger.py step TD-001 --step "<the step>"`')
expect("a question ledger.py ask writes passes", "gates", pr(ask("TD-001", FILE, session="s"), OTHER), "pass")
expect("a second person's gate on one entry is refused", "gates",
       pr(edited("TD-002", (f"**Blocked by:** {D}", f"**Blocked by:** {D}, decision (Robin)"))), "fail", "one person's gate at a time")

renumbered = entry("TD-031", "decision (Kim)", title="A gate with no sentence", log=[f"{TODAY}: gate added: decision (Kim)"])
expect("an entry renumbered with a new line of a gate it held gains no gate (ledgerboard v4.2)", "gates",
       pr({at("TD-026"): None, at("TD-031"): renumbered}), "pass")
expect("a new entry with that text gains one", "gates", pr({at("TD-031"): renumbered}), "fail", "TD-031 gains decision (Kim)")

short = entry("TD-031", "decision (Kim)", Q)   # TD-017 under another number, its `gate added` line gone
expect("an entry renumbered without a Log line of its gate gains that gate (ledgerboard v4.3)", "gates",
       pr({at("TD-017"): None, at("TD-031"): short}), "fail", "TD-017 drops decision (Kim)", "TD-031", "does not list Kim")

# --- 4. the person's own road, in a pull request with other files
yes = LBL.plan_answer(led(), "TD-002", "Yes", "Pat")
expect("the person's answer takes its gate off, other files beside it", "gates", pr(yes, OTHER), "pass")
expect("a delegate's, under the base's grant, does too", "gates", pr(LBL.plan_answer(led(), "TD-018", "Yes", "Pat", delegate="lead"), OTHER), "pass")
wide = LBL.plan_answer(LBL.Ledger("docs/ledger", {**led().files, "docs/ledger/README.md": README.replace("(wording)", "(wording, spending)")}, True),
                       "TD-019", "Yes", "Pat", delegate="lead")
expect("a delegate's the base does not grant is refused", "gates", pr(wide, OTHER), "fail", "not by the person's own write")
both = LBL.plan_answer(led(), "TD-013", "Yes", "Pat")
check("the answer on a covering entry writes its part", at("TD-014") in both.changes, sorted(both.changes))
expect("the answer takes the gates of the parts it covers off", "gates", pr(both, OTHER), "pass")

# --- 5. the review row: the one verdict
P = "shiftlead: person {} (session n/a)".format
STEM = f"{AGO}-0123abcd"
(NOTE_AT,) = OLD_NOTE
NOTE_ID = os.path.basename(NOTE_AT)[:-3]


def closed_note():
    """The old note closed today by the board's own `done`, as {path: text}."""
    fresh()
    r = board("done", "docs/user_attention", "--id", NOTE_ID, "--why", "thirty days old")
    assert r.returncode == 0, r.stderr
    there = f"docs/user_attention/archive/{TODAY[:7]}/{NOTE_ID}.md"
    with open(there, encoding="utf-8") as f:
        return {NOTE_AT: None, there: f.read()}


shut_note = closed_note()
# an answer label that holds a bar, on a question that names no Lifts (ledgerboard v4.3)
barred = LBL.plan_left_answer(led(), "Pat", "**Ask:** Which one?\n\n**Answers:** Go \\| go later — a session builds it | No — a session stops\n",
                              "No", about="TD-020")
check("a left answer keeps a bar inside an offered label", "\n**Lifts:** Go \\| go later | No\n" in barred.changes[at("TD-020")],
      barred.changes[at("TD-020")])
writes = {
    f"notes {NOTE_ID}": shut_note,
    "left-answer TD-001": LBL.plan_left_answer(led(), "Pat", FILE, "No", about="TD-001"),
    "left-answer TD-020": barred,
    "check-build TD-025 TD-030": LBL.plan_check_build(led(), "TD-025", EVENT, "broken", "gate-sweep", "TD-030", take="abc123"),
    "answer TD-002": yes,
    "answer TD-013": both,
    "answer TD-018": LBL.plan_answer(led(), "TD-018", "Yes", "Pat", delegate="lead"),
    "answer TD-003": LBL.plan_answer(led(), "TD-003", "Not yet", "Pat"),
    "answer TD-005": LBL.plan_answer(led(), "TD-005", "have a session do it", "Pat"),
    "answer TD-007": LBL.plan_answer(led(), "TD-007", "Done", "Pat"),
    "ask TD-001": ask("TD-001", FILE),
    "ask TD-002": cover,
    "ask TD-020": ask("TD-020", FILE, mark="n-1"),   # a question for a stage, with the home's mark (TD-429)
    "ask TD-004": ask("TD-004", FILE, mark="n-2"),   # and one asked again after Not clear
    "step TD-001": LBL.plan_step(led(), "TD-001", "Turn the key.", person="Pat", last=True),
    "done TD-001": LBL.plan_done(led(), "TD-001", by="Pat", words="no longer wanted"),
    "design TD-001": LBL.plan_design(led(), "TD-001", by="Pat", words="think again"),
    "archive TD-024": LBL.plan_archive(led(), "TD-024", "Pat said No"),
    f"number TD-030={STEM}": LBL.plan_number(led(), [(f"{STEM}.md", "TD-030", "abc123")]),
    "new TD-030": LBL.plan_new(led(), "TD-030", "Turn the key", [("Priority", "Medium"), ("Type", "debt")], [("Why", "It is locked.")],
                              take="abc123", step={"sentence": "Turn the key.", "last": True}, person="Pat"),
}
check("a last step's Done writes the live check that waited too", len(writes["answer TD-007"].changes) == 3, sorted(writes["answer TD-007"].changes))
for tid, nonce in (("TD-020", "n-1"), ("TD-004", "n-2")):
    made = writes[f"ask {tid}"].changes[at(tid)]
    check(f"{tid}'s marked question ends in its mark", made.endswith(f"- {TODAY}: asked by the stage record: {nonce}\n"), made)
for act, made in writes.items():
    got = rowed("review", pr(made, title=P(act)))
    check(f"person {act}: the review row passes with no comment, as person-write", got["status"] == "pass" and got.get("carve_out") == "person-write", got)
    for name, other in (("code", OTHER), ("a docs file", {"docs/note.md": "changed\n"})):
        expect(f"person {act}, with {name} changed: review", "review", pr(made, other, title=P(act)), "fail", "does not pass as one")
expect("a file that is no text beside it: review", "review", pr(yes, {"pic.bin": b"\xff\x00"}, title=P("answer TD-002")), "fail", "row_person_write_pr: Unreadable: pic.bin")
for path, after in (("crlf.txt", "one\ntwo\n"), ("docs/crlf.md", "one\ntwo\n"), ("docs/odd.md", "odd \ufffd\n")):
    expect(f"{path} rewritten in bytes the texts do not show: review", "review", pr(yes, {path: after}, title=P("answer TD-002")), "fail", path)
os.umask(0o022)
fresh()
put({**yes.changes, "run.sh": "x\n"})
os.chmod("run.sh", 0o755)
expect("a new executable beside it: review", "review", commit(P("answer TD-002")), "fail", "run.sh changes in its file mode")
expect("a file taken away beside it: review", "review", pr(yes, {"src.txt": None}, title=P("answer TD-002")), "fail", "src.txt")
expect("the entry with carriage returns: review", "review",
       pr({at("TD-002"): yes.changes[at("TD-002")].replace("\n", "\r\n")}, title=P("answer TD-002")), "fail", "carriage return")
fresh(); put(yes.changes); os.chmod(at("TD-002"), 0o755)
expect("the entry made executable: review", "review", commit(P("answer TD-002")), "fail", "file mode")
expect("a title that is not the commit's subject: review", "review", pr(yes, title=P("answer TD-002"), subject=P("answer TD-003")), "fail", "not its commit's subject")
fresh(); put(OTHER); commit("one"); put(yes.changes)
expect("two commits: review", "review", commit(P("answer TD-002")), "fail", "not one commit")
expect("an answer dated days before the opening: review", "review",
       pr(LBL.plan_answer(led(), "TD-002", "Yes", "Pat", today=AGO), title=P("answer TD-002")), "fail", "outside")
expect("a step found done: review", "review", pr(LBL.plan_found(led(), "TD-005", "read in the log", "s"), title=P("answer TD-005")), "fail")
marked = ask("TD-001", FILE, mark="n-1")
expect("a marked question passes the gates row, other files beside it", "gates", pr(marked, OTHER), "pass")
text, line = marked.changes[at("TD-001")], f"- {TODAY}: asked by the stage record: n-1\n"
for what, other in (("a mark that is not the Log's last line", text + f"- {TODAY}: a word more\n"),
                    ("a mark in other words", text.replace("asked by the stage record:", "asked by a stage:")),
                    ("a mark before the question's own line", text.replace(line, "").replace("**Log:**\n", "**Log:**\n" + line))):
    assert other != text, what
    expect(f"{what}: review", "review", pr({at("TD-001"): other}, title=P("ask TD-001")), "fail", "does not pass as one")
release = ask("TD-010", covers("TD-011") + "\n", session="s", release=["TD-012"])
expect("a question that lets a part go: review", "review", pr(release, title=P("ask TD-010")), "fail", "TD-012")
expect("which the gates row passes", "gates", pr(release), "pass")
expect("a question that gives an entry a Scope: review", "review", pr(ask("TD-001", FILE, scope="wording"), title=P("ask TD-001")), "fail", "Scope:")
expect("a delegate's answer the base does not grant: review", "review", pr(wide, title=P("answer TD-019")), "fail", "does not pass as one")
merged = pr(yes, title=P("answer TD-002"), subject=P("answer TD-002") + " (#5)", state="merged")
got = rowed("review", merged)
check("merged, it passes under its squash subject", got.get("carve_out") == "person-write", got)
main, sha = git("rev-parse", "origin/main"), merged["merge_sha"]
git("checkout", "-q", "--detach", main)   # a history with a Merged-by: before the merge
git("commit", "-q", "--allow-empty", "-m", "first\n\nMerged-by: t")
git("cherry-pick", sha)
sha = git("rev-parse", "HEAD")
git("update-ref", "refs/remotes/origin/main", sha)
out = C.merged_outside(os.getcwd(), [{"pr": 5, "state": "MERGED", "merge_sha": sha, "rows": [got]}])
git("update-ref", "refs/remotes/origin/main", main)
check("--since lists it as a tool merge", out["tool"] == [5] and not out["listed"], out)

# the carve-outs it stands in place of pass nothing here; the sweep's lifts and the rank file's go on
lifted = LB.lift_subject("TD-002", D, "shiftlead")
expect("a lift under the old subject: review", "review", pr(yes, title=lifted), "fail")
board_edit = LB.subject("shiftlead", "done", "The cache was cold", id=NOTE_ID)
old_edit = pr(shut_note, title=board_edit)
check("a board edit the old carve-out passes", C.row_board_edit_pr(old_edit, os.getcwd()) is not None)
expect("is none here: review", "review", old_edit, "fail")
real, C.moved_at = C.moved_at, lambda *_: 1 / 0
expect("nor where the ledger's version cannot be read", "review", old_edit, "fail", "the ledger's version: ZeroDivisionError")
C.moved_at = real
real, C._asking_tree = C._asking_tree, lambda *_: None
expect("a ledger that cannot be read for who may be asked: the board row is unknown and says so", "board", old_edit, "unknown",
       "docs/ledger/README.md", "is unreadable")
C._asking_tree = real
sweep = LB.sweep_subject(TODAY, 1)
until = {at("TD-022"): LB.lift_gate(read(at("TD-022")), f"until {AGO}", "gate-sweep", today=TODAY)}
got = rowed("review", pr(until, title=sweep))
check("a gate sweep's lifts pass as they did", got.get("carve_out") == "gate-sweep-lifts", got)
got = rowed("review", pr({"docs/ledger/rank.yml": "TD-001: a1\n"}, title="queue: rank TD-001 (shiftlead)"))
check("so does a rank edit", got.get("carve_out") == "queue-edit", got)

# --- 6. the person and reach rows read the ledger's lines
def readme(a, b, text=README):
    assert a in text
    return {"docs/ledger/README.md": text.replace(a, b)}


expect("a changed People: fails the person row", "person", pr(readme("Pat, Robin", "Pat, Robin, Lee")), "fail", "the ledger's People: is the person's")
expect("so does a changed Delegates: grant", "person", pr(readme("(wording)", "(wording, spending)")), "fail", "the ledger's Delegates: grants")
expect("and a Delegates: line taken away", "person", pr(readme("Delegates: lead for Pat (wording)\n", "")), "fail", "Delegates:")
expect("and a second one, a fault that ends the grant", "person", pr(readme("Live ref:", "Delegates: lead for Pat (wording)\nLive ref:")), "fail", "Delegates:")
expect("and a first Not answers: line", "person", pr(readme("Live ref:", "Not answers: Say that again\nLive ref:")), "fail", "the ledger's Not answers: is the person's")
expect("merged, it is a ⚠", "person", pr(readme("Pat, Robin", "Pat"), state="merged"), "pass", "⚠ the ledger's People:")
lost = {"state": "merged", "merge_sha": "0" * 40, "files": ["docs/ledger/README.md"]}
expect("merged and out of reach, it is not checked", "person", lost, "na")
expect("open and out of reach, it is unknown", "person", {**lost, "state": "open", "head_sha": "0" * 40}, "unknown", "People: or Not answers: cannot be ruled out")
expect("their order and case are no change", "person", pr(readme("Pat, Robin", "robin, Pat")), "na")
expect("another line of the README is not the person's", "person", pr(readme("Words.", "Other words.")), "na")
expect("the board's README there says nothing of it", "person", pr({"docs/user_attention/README.md": "# Board\n\nLedgerboard: 3\nPeople: Lee\n"}), "na")
expect("a ledger README renamed away fails", "person", pr({"docs/ledger/README.md": None, "docs/ledger/old.md": README}), "fail", "People:")
expect("and one moved out of docs/ whole", "person", pr({"docs/ledger/README.md": None, "old.md": README}), "fail", "People:")

# --- 7. the board row: notes alone
((path, text),) = item("fyi", text="The cache is warm").items()
expect("a note with a Due: by hand fails the board row", "board", pr({path: text.replace("**Kind:** fyi\n", f"**Kind:** fyi\n**Due:** {TODAY}\n")}), "fail", "Due")
for who, status in (("Robin", "pass"), ("Lee", "fail")):
    fresh()
    r = board("decide", "docs/user_attention", "--id", NOTE_ID, "--answer", "seen", "--by", who)
    assert r.returncode == 0, r.stderr
    expect(f"a note decided by {who}: the board row asks the ledger's People:", "board", commit("x"), status, *(["Lee, who is not on"] if who == "Lee" else []))
fyi = item("fyi", text="The cache is warm")
expect("a new note passes the board row", "board", pr(fyi), "pass")
expect("a step put on the board fails it", "board", pr(item("act", text="**Turn the key.** Now.", due=TODAY)), "fail", "holds notes alone")

# --- 7b. entries with no number yet, and the stamps, as the direct audit and a service account's own PR read them (TD-396)
UN = "docs/ledger/unnumbered/"


def filed(title="The nightly job fails", *, day=TODAY, person=None, **kw):
    fields = [("Priority", "Low"), ("Type", "debt"), ("Added", day), ("Location", "a.py")]
    if person:
        kw["person"] = person
        fields = fields[:2]
    return LBL.plan_new(led(), None, title, fields, [("Why", "It fails."), ("Fix", "Mend it."), ("Done when", "It passes.")], today=day, **kw).changes


def direct(changes, subject="bot: file"):
    p = pr(changes, title=subject)
    return C.classify_direct(os.getcwd(), p["head_sha"], subject, git("diff", "--name-only", "HEAD^", "HEAD").splitlines())


def audited(what, changes, cls, *words):
    got = direct(changes)
    check(f"direct: {what}", got[0] == cls and all(w in got[1] for w in words), got)


STEP = {"sentence": "Turn the key.", "last": True}
QUESTION = {"sections": LB.question_sections(FILE), "due": TODAY}
two = {**filed(), **filed("Another", question=QUESTION, person="Pat")}
one = filed()
((up, ut),) = one.items()
waits = LBL.plan_new(led(), None, "It waits", [("Priority", "Low"), ("Type", "debt"), ("Blocked by", "TD-001")], [("Why", "w")], today=TODAY).changes
audited("one new entry with no number", one, "unnumbered", "1 new")
audited("two, a question among them", two, "unnumbered", "2 new")
audited("one with a last step", filed(step=STEP, person="Robin"), "unnumbered")
audited("one that waits on another entry", waits, "unnumbered")
audited("with a file of code beside it", {**one, **OTHER}, "fail", "src.txt")
audited("with an entry beside it", {**one, at("TD-001"): read(at("TD-001")) + "\n"}, "fail", "TD-001.md")
audited("under a name the writer does not give", {UN + "note.md": ut}, "fail", "note.md")
audited("a standing one edited", {f"{UN}{STEM}.md": read(f"{UN}{STEM}.md") + "\nMore.\n"}, "fail", "edits or removes")
audited("a standing one removed", {f"{UN}{STEM}.md": None}, "fail", "edits or removes")
audited("headed with an id", {up: ut.replace("## The", "## TD-099: The")}, "fail", "is not as")
audited("fields out of the writer's order", {up: ut.replace("**Priority:** Low\n**Type:** debt\n", "**Type:** debt\n**Priority:** Low\n")}, "fail", "is not as")
audited("a section the writer has no flag for", {up: ut.replace("**Fix:**", "**Notes:** n\n\n**Fix:**")}, "fail", "is not as")
audited("an id take of its own", {up: ut.replace("**Status:** Open\n", "**Status:** Open\n**Id take:** abc123\n")}, "fail", "is not as")
audited("a Blocked by that names one with no number", {up: ut.replace("**Status:** Open\n", f"**Status:** Open\n**Blocked by:** unnumbered/{STEM}.md\n")}, "fail", "is not as")
audited("carriage returns", {up: ut.replace("\n", "\r\n")}, "fail", "carriage return")
audited("a question under a Scope:", filed(question={**QUESTION, "scope": "wording"}, person="Pat"), "fail", "Scope")
for line in ("**Scope:** wording", f"**Due:** {TODAY}", f"**Asks again:** {TODAY}", "**Doer:** person"):
    audited(f"a hand-made {line} with no gate", {up: ut.replace("**Status:** Open\n", f"**Status:** Open\n{line}\n")}, "fail", "is not as")
audited("a title its writer refuses", {up: ut.replace("## The nightly job fails", "## `gate_sweep.py` fails in files/scripts/x.py")}, "fail", "the title")
bad_q = LB.question_sections(FILE)
bad_q["answers"] = "Yes — it happens | No — nothing"
audited("answers its writer refuses", filed(question={**QUESTION, "sections": bad_q}, person="Pat"), "fail", "Answers")
# what ledger.py itself writes, each flag's way
for what, flags in (("a question given another Added", ["--question", "q", "--person", "Pat", "--due", TODAY, "--fix", "w", "--done-when", "w", "--added", AGO]),
                    ("a last step given another Added", ["--last-step", "Turn the key.", "--person", "Pat", "--added", AGO]),
                    ("fields, a Fix and a Done when", ["--field", "Kind=build", "--field", "Owner=grinder", "--location", "a.py", "--blocked-by", "TD-001",
                                                       "--fix", "w", "--done-when", "w", "--added", AGO])):
    fresh()
    with open("../q", "w") as fh: fh.write(FILE)
    with open("../w", "w") as fh: fh.write("It fails.\n\nEach night.\n")
    r = subprocess.run([sys.executable, f"{C.__file__.rsplit('/', 1)[0]}/ledger.py", "new", "--unnumbered", "--title", "The nightly job fails", "--priority", "Low",
                        "--type", "debt", "--why", "../w", *(f"../{x}" if x in "qw" else x for x in flags)], capture_output=True, text=True)
    commit("bot: file")
    names = git("diff", "--name-only", "HEAD^", "HEAD").splitlines()
    got = C.classify_direct(os.getcwd(), git("rev-parse", "HEAD"), "x", names)
    check(f"direct: ledger.py's own file with {what}", r.returncode == 0 and got[0] == "unnumbered", (r.stderr, got))
answered = filed(question=QUESTION, person="Pat")
((qp, qt),) = answered.items()
audited("an answer of the person's written into it", {qp: qt.rstrip("\n") + f'\n- {TODAY}: answered: decision (Pat) — by Pat; "Yes"\n'}, "fail", "is not as")
audited("a board append", fyi, "fail", "--unnumbered")
README_NOW = read("docs/ledger/README.md")
stamped = README_NOW.replace("\nWords.", f"\nSwept: {TODAY} (h, quick)\nSwept-deep: {TODAY} (h, deep)\nWords.")
assert stamped != README_NOW
audited("the stamps alone in the ledger's README.md", {"docs/ledger/README.md": stamped}, "stamp", "ledger's README.md")
audited("a stamp with another line", {"docs/ledger/README.md": stamped + "More.\n"}, "fail", "beyond")
audited("a stamp with an entry", {"docs/ledger/README.md": stamped, **one}, "fail", "README.md")

# a submodule moved beside it, which .gitmodules says to ignore, is seen
main = git("rev-parse", "origin/main")
git("checkout", "-q", "--detach", main)
put({".gitmodules": '[submodule "sub"]\n\tpath = sub\n\turl = ./sub\n\tignore = all\n'})
git("add", ".gitmodules")
git("update-index", "--add", "--cacheinfo", f"160000,{main},sub")
git("commit", "-q", "-m", "base")
put(one)
git("add", up)
git("update-index", "--cacheinfo", f"160000,{git('rev-parse', 'HEAD')},sub")
git("commit", "-q", "-m", "bot: file")
git("update-ref", "refs/remotes/origin/main", "HEAD")
C.FORGE.subject_re = re.compile(r"\(#\d+\)$")
got = C.direct_commits(os.getcwd(), C.since_date("1d"))["commits"][0]
git("update-ref", "refs/remotes/origin/main", main)
check("direct: a submodule moved beside a new entry fails", got["class"] == "fail" and "sub" in got["detail"], got)

got = rowed("review", pr(two, title="bot: file two"))
check("by a PR of its own it passes the review row as unnumbered", got["status"] == "pass" and got.get("carve_out") == "unnumbered", got)
expect("with another file it takes review", "review", pr({**two, **OTHER}, title="bot: file two"), "fail")
fresh(); put(one); commit("one"); put(waits)
expect("in two commits it takes review", "review", commit("bot: file two"), "fail")
filing = pr(two, title="x")
got = C.row_ledger(filing, os.getcwd())
check("the ledger row asks no id take of it, and reads no id in its name", got["status"] == "na" and "ledger fields checked" in got["detail"] and "⚠" not in got["detail"], got)
expect("its question passes the gates row", "gates", filing, "pass")
for field, value in (("Blocked by", f"unnumbered/{STEM}.md"), ("Part of", f"unnumbered/{STEM}.md")):
    named = pr({at("TD-001"): read(at("TD-001")).replace("**Status:** Open\n", f"**Status:** Open\n**{field}:** {value}\n")}, title="x")
    got = C.row_ledger(named, os.getcwd())
    check(f"a {field} that names one fails the ledger row", got["status"] == "fail" and STEM in got["detail"], got)
    named = pr({up: ut.replace("**Status:** Open\n", f"**Status:** Open\n**{field}:** {value}\n")}, title="x")
    got = C.row_ledger(named, os.getcwd())
    check(f"so does the {field} of another with no number", got["status"] == "fail" and STEM in got["detail"], got)

# a far-reaching build's Go is checked against the ledger's People:
fresh()
put({"docs/cadence.toml": '[far-reaching]\npaths = ["src.txt"]\n', "docs/reviews/TD-002.md": "# r\n\n**Reach:** far\n**Go by:** Robin\n",
     "docs/reviews/TD-003.md": "# r\n\n**Reach:** far\n**Go by:** Lee\n"})
publish("reach")
expect("a Go by one the ledger's People: lists passes the reach row", "reach", pr(OTHER, title="TD-020: b"), "pass", "Go is by Robin")
expect("a Go by one it does not list fails it", "reach", pr(OTHER, title="TD-021: b"), "fail", "not on the ledger's People: (Pat, Robin)")

# --- 7c. a file that is not there, one that is no text and a commit git does not have are three things (TD-453)
def reads(fn, *args):
    """What ``fn`` gives in this repo, or the words of its refusal."""
    try:
        return fn(os.getcwd(), *args)
    except C.Unreadable as e:
        return f"unreadable: {e}"


LR, NO_COMMIT, FIRST = "docs/ledger/README.md", "0" * 40, git("rev-list", "--max-parents=0", "origin/main")
bare = pr({LR: None})["head_sha"]          # as a v1 ledger, which has none
odd = pr({LR: b"Ledgerboard: 4\n\xff\n"})
gone = pr({"src.txt": "its object is lost\n"})["head_sha"]
blob = git("rev-parse", f"{gone}:src.txt")
fresh()
os.remove(f".git/objects/{blob[:2]}/{blob[2:]}")
for what, fn, args, want in (
        ("_show: a file gives its text", C._show, (FIRST, "src.txt"), "code\n"),
        ("a missing file gives None", C._show, (FIRST, "none.txt"), None),
        ("a directory is no file", C._show, (FIRST, "docs"), None),
        ("a file that is no text is unreadable", C._show, (FIRST, "pic.bin"), f"unreadable: pic.bin at {FIRST} is not text"),
        ("a file whose object is lost is unreadable", C._show, (gone, "src.txt"), f"unreadable: git cannot read src.txt at {gone}"),
        ("a commit git does not have is unreadable", C._show, (NO_COMMIT, "src.txt"), f"unreadable: git cannot read the commit {NO_COMMIT}"),
        ("moved_at: a moved ledger", C.moved_at, (FIRST,), True),
        ("a ledger with no README.md has not moved", C.moved_at, (bare,), False),
        ("one whose README.md is no text cannot be told", C.moved_at, (odd["head_sha"],), f"unreadable: {LR} at {odd['head_sha']} is not text"),
        ("nor can a commit git does not have", C.moved_at, (NO_COMMIT,), f"unreadable: git cannot read the commit {NO_COMMIT}"),
        ("_asking_tree: with no ledger README.md it is the board's", C._asking_tree, (bare,), C._board_tree(os.getcwd(), bare)),
        ("with one that is no text it is None", C._asking_tree, (odd["head_sha"],), None),
        ("and at a commit git does not have", C._asking_tree, (NO_COMMIT,), None),
        ("_far_globs: with no settings file nothing is far-reaching", C._far_globs, (FIRST,), ([], "the base has no docs/cadence.toml")),
        ("a base git does not have is not read as that", C._far_globs, (NO_COMMIT,), f"unreadable: git cannot read the commit {NO_COMMIT}")):
    got = reads(fn, *args)
    check(what, got == want, got)
# the first commit as a merged PR's: its parent is a commit git does not have
rootless = {"number": 5, "ref": "#5", "state": "merged", "merge_sha": FIRST, "head_sha": FIRST, "files": ["src.txt"],
            "title": P("answer TD-002"), "created_at": NOW.isoformat(), "merged_at": NOW.isoformat()}
expect("a base git does not have: the reach row is unknown", "reach", {**rootless, "title": "TD-020: b"}, "unknown", "git cannot read the commit")
expect("the review row takes no carve-out and says why", "review", rootless, "fail", "the ledger's version: Unreadable")
expect("the person row cannot rule a change out", "person", {**rootless, "files": [LR]}, "unknown", "cannot be ruled out")
expect("nor one that names no preamble: a rename away from it shows only the new name", "person", {**rootless, "files": ["docs/note.md"]},
       "unknown", "git cannot read the commit")
expect("nor one that lists nothing under docs/", "person", rootless, "unknown", "git cannot read the commit")
expect("a ledger README.md that is no text: the person row is unknown", "person", odd, "unknown", "cannot be ruled out")
got = C.classify_direct(os.getcwd(), FIRST, "x", ["docs/user_attention/README.md"])
check("direct: a commit whose parent cannot be read fails, naming it", got[0] == "fail" and "cannot be told" in got[1], got)

# a lost object of the board, of the source list and of a directory, each still listed by its tree (TD-471)
def lose(spec):
    """Take the loose object ``spec`` names out of the repo, as a damaged clone lacks it; gives what puts it back."""
    oid = git("rev-parse", spec)
    path = f".git/objects/{oid[:2]}/{oid[2:]}"
    os.rename(path, f"{path}.lost")
    return lambda: os.rename(f"{path}.lost", path)


def tripped(rule, p):
    (got,) = C._pr_rows(p, os.getcwd(), (rule,))   # which makes a row that trips unknown
    return got


BR, STUB, SRC, NOTE = "docs/user_attention/README.md", "docs/user_attention.md", "docs/ledger/log-sources.toml", "docs/user_attention/x.md"
before = git("rev-parse", "origin/main")
fresh()
put({BR: BOARD_README + "Lost at one end.\n", STUB: "The board is a directory.\n", SRC: "# no source yet\n", NOTE: "a note\n"})
publish("a board and a source list")
base = git("rev-parse", "origin/main")
whole = C._board_tree(os.getcwd(), base)
check("the board's reader gives the files of a whole tree", {BR, STUB, NOTE} <= set(whole or {}), whole)
for path in (BR, STUB, NOTE):
    back = lose(f"{base}:{path}")
    got = C._board_tree(os.getcwd(), base)
    check(f"_board_tree: with {path}'s object lost it is None", got is None, got)
    back()
edit = pr({BR: BOARD_README + "Changed.\n"})
back = lose(f"{base}:{BR}")
expect("a board README.md whose object is lost at the base: the board row is unknown", "board", edit, "unknown", "unreadable")
back()
unmoved = pr({BR: BOARD_README + "Changed.\n", LR: "# Ledger\n"})   # its head's preamble is the board's
back = lose(f"{unmoved['head_sha']}:{BR}")
expect("and at the head: the person row is unknown", "person", unmoved, "unknown", "cannot be ruled out")
back()
declared = pr({SRC: "# another\n"})
back = lose(f"{declared['head_sha']}:{SRC}")
got = tripped("sources", declared)
check("a source list whose object is lost: the sources row is unknown, naming it", got["status"] == "unknown" and f"{SRC} at" in got["detail"], got)
back()
taken = pr({SRC: None, "docs/ledger/old-sources.toml": "# no source yet, moved\n"})
taken["files"] = ["docs/ledger/old-sources.toml"]   # as the forge lists a rename
back = lose(f"{base}:{SRC}")
expect("a source list taken away, its object lost at the base: seen as gone", "person", taken, "fail", SRC)
back()
back = lose(f"{base}:docs/ledger")
got = tripped("person", taken)
check("the ledger's directory lost at the base: the person row is unknown", got["status"] == "unknown" and "git cannot read" in got["detail"], got)
back()
git("update-ref", "refs/remotes/origin/main", before)

for what, path in (("design's review record", "docs/reviews/TD-002.md"), ("build's entry", at("TD-020"))):
    before = git("rev-parse", "origin/main")
    fresh()
    put({path: b"\xff\n"})
    publish("no text")
    (got,) = C._pr_rows(pr(OTHER, title="TD-020: b"), os.getcwd(), ("reach",))   # which makes a row that trips unknown
    check(f"a {what} that is no text: the reach row is unknown", got["status"] == "unknown" and f"{path} at" in got["detail"], got)
    git("update-ref", "refs/remotes/origin/main", before)

# --- 8. the pull request that moves a repo
BOARD = "docs/user_attention"
OLD_README = "# Ledger\n\nLedgerboard: 2\n" + FIELDS + "\nWords.\n"
LINES = "People: Pat, Robin\nDelegates: lead for Pat (wording)\n"
repo("mover", {
    "docs/ledger/README.md": OLD_README,
    at("TD-001"): entry("TD-001"),
    at("TD-002"): entry("TD-002", "decision (Pat), decision (Robin)", Q, log=[ADDED, f"{AGO}: gate added: decision (Robin)"]),
    at("TD-003"): entry("TD-003", D, Q, log=[ADDED]),
    f"{BOARD}/README.md": f"# Board\n\nLedgerboard: 3\n{LINES}",
    "docs/user_attention.md": LB.board_stub("Board", "user_attention"),
})


def ask_item(text, context):
    r = board("add", BOARD, "--host", "h", "--kind", "decide", "--text", text, "--due", TODAY, "--context", context, "--answer",
              "Yes — I'll say so and a session builds it", "--answer", "No — a session closes it", "--lift", "Yes", "--detail",
              json.dumps({"context": "c", "question": text, "recommended": "only you know"}))
    assert r.returncode == 0, r.stderr


ask_item("Shall we warm the cache?", f"TD-003 {D}")          # the entry's own question
ask_item("Is it ready to go out?", f"TD-003 {D}")            # another on the same gate: listed, filed as its own entry
ask_item("Should the cache be warmed?", f"TD-003 {D}")       # the first in other words: listed, settled by hand
publish("the board's questions")
base = git("rev-parse", "HEAD")


def move():
    """The move as a session makes it: migrate-body, the declaration, take-board, the listed item settled."""
    fresh()
    ledger = "docs/ledger"
    put(LBL.plan_migrate_body(LBL.Ledger.open(ledger), moved_from_commit=base).changes)
    put({f"{ledger}/README.md": open(f"{ledger}/README.md").read().replace("Ledgerboard: 2", "Ledgerboard: 4")})
    parted = LBL.plan_migrate_body(LBL.Ledger.open(ledger), takes=[("TD-004", "abc")], board=BOARD)
    put(parted.changes)
    first = LBL.plan_take_board(LBL.Ledger.open(ledger), BOARD)
    put(first.changes)
    return parted, first


def settle():
    """The two listed items: one asks something else, the other the entry's question in other words."""
    ids = {it.words: it.id for it in LB.load_board(BOARD, lambda d: LBL.fs_ls(d), LBL.fs_read).items}
    own = next(i for w, i in ids.items() if "ready to go out" in w)
    same = next(i for w, i in ids.items() if "be warmed" in w)
    put(LBL.plan_ask(LBL.Ledger.open("docs/ledger"), "TD-003", FILE, person="Pat").changes)
    r = board("done", BOARD, "--id", same, "--why", "asked on TD-003")
    assert r.returncode == 0, r.stderr
    put(LBL.plan_take_board(LBL.Ledger.open("docs/ledger"), BOARD, takes=[("TD-005", "abd")], own=[own]).changes)


parted, first = move()
check("the move parts two people's gates carries the entry's own question over, and lists two items", len(parted.info["parted"]) == 1 and len(first.info["listed"]) == 2, (parted.info, first.info))
half = commit("ledger: move the repo")
expect("a move that leaves a question on the board fails the gates row", "gates", half, "fail", "a moved repo's board holds notes alone")
move()
settle()
done = commit("ledger: move the repo")
expect("a repo's move passes the gates row", "gates", done, "pass")
expect("and the board row", "board", done, "pass")
expect("and the person row, its lines said as the board said them", "person", done, "na")
got = rowed("review", done)
check("and takes ordinary review", got["status"] == "fail" and not got.get("carve_out"), got)
moved_files = {p: open(p).read() for p in done["files"] if os.path.exists(p)}


def moved_but(changes, title="ledger: move the repo"):
    move()
    settle()
    put(changes)
    return commit(title)


part_text = moved_files[at("TD-004")]
expect("a move that drops a person's gate fails", "gates", moved_but({at("TD-004"): part_text.replace("**Blocked by:** decision (Robin)\n", "")}), "fail",
       "TD-002 held decision (Robin) at the base and holds it no longer")
expect("even under the migrate commit's subject", "gates",
       moved_but({at("TD-004"): None}, title="ledger: migrate v4.1 (3 entries)"), "fail", "TD-002 held decision (Robin)")
second = part_text.replace("TD-004", "TD-007").replace("**Ask:**", "**Was asked:**")
expect("a second part holding the same parted gate is a gate added (ledgerboard v4.2)", "gates", moved_but({at("TD-007"): second}), "fail",
       "TD-007 gains decision (Robin)")
grants = moved_files["docs/ledger/README.md"]
expect("a move whose grant differs from the board's fails the person row", "person",
       moved_but({"docs/ledger/README.md": grants.replace("(wording)", "(wording, spending)")}), "fail", "the ledger's Delegates: grants (not as the board had it)")
expect("so does one whose People: differs", "person", moved_but({"docs/ledger/README.md": grants.replace("Pat, Robin", "Pat, Robin, Lee")}), "fail",
       "the ledger's People: (not as the board had it)")

expect("and one whose Not answers: differs", "person", moved_but({"docs/ledger/README.md": grants.replace("(wording)", "(wording)\nNot answers: Hold")}), "fail",
       "the ledger's Not answers: (not as the board had it)")

# --- 9. a repo that has not moved
expect("not moved: a decision still wants its board item", "gates", pr(edited("TD-001", ON, question, log=[f"gate added: {D}"])), "fail", "no open decide item", "board_edit.py add")
expect("not moved: the ledger README's People: is nobody's", "person", pr({"docs/ledger/README.md": OLD_README + "People: Lee\n"}), "na")
expect("not moved: the board's still is the person's", "person", pr({f"{BOARD}/README.md": f"# Board\n\nLedgerboard: 3\n{LINES.replace('Robin', 'Lee')}"}), "fail", "the board's People: is the person's")
expect("not moved: a person's write is no carve-out", "review", pr(edited("TD-001", ("Do the work.", "Do it.")), title=P("answer TD-001")), "fail")

# --- 9b. what the default branch has gained since the move was made (TD-452)
SINCE = "the default branch has changed since this move was made: "


def later(*writes, on=None):
    """The default branch with ``writes`` landed on it after the move was made; ``on`` a commit to start from."""
    git("update-ref", "refs/remotes/origin/main", on or base)
    fresh()
    for w in writes:
        w() if callable(w) else put(w)
    publish("landed since")
    return git("rev-parse", "HEAD")


def items():
    return {it.words: it for it in LB.load_board(BOARD, lambda d: LBL.fs_ls(d), LBL.fs_read).items}


def rewritten(words, a, b):
    path = f"{BOARD}/{next(it for w, it in items().items() if words in w).path}"
    with open(path) as f:
        text = f.read()
    assert a in text, (path, a)
    put({path: text.replace(a, b)})


def closed(words):
    r = board("done", BOARD, "--id", next(it.id for w, it in items().items() if words in w), "--why", "over")
    assert r.returncode == 0, r.stderr


def asked_on_one():
    put(edited("TD-001", ON, (question[0], question[1].replace("warm the cache", "paint the shed")), log=[f"gate added: {D}"]))
    ask_item("Shall we paint the shed?", f"TD-001 {D}")


def named(p, what, status, *things):
    """The gates row of ``p``: ``status``, naming each of ``things`` and nothing else of what came since."""
    got = rowed("gates", p)
    check(what, got["status"] == status and all(SINCE + t in got["detail"] for t in things) and got["detail"].count(SINCE) == len(things),
          f"{got['status']} {got['detail']}")
    return got


fresh()
ids = {w: it.id for w, it in items().items()}
CHANGED, GONE = (next(i for w, i in ids.items() if words in w) for words in ("ready to go out", "be warmed"))
drop_robin = ("**Blocked by:** decision (Pat), decision (Robin)", "**Blocked by:** decision (Pat)")
asked_since = later(asked_on_one)
fresh()
ADDED_ITEM = next(it.id for w, it in items().items() if "paint the shed" in w)
much = later(edited("TD-002", drop_robin), edited("TD-003", ("cache?", "cache now?")),
             lambda: rewritten("ready to go out", "ready to go out", "ready to go out today"), lambda: closed("be warmed"), on=asked_since)
six = [f"board item {ADDED_ITEM} added", f"board item {CHANGED} changed", f"board item {GONE} gone", "TD-001's gate added", "TD-002's gate gone",
       "TD-003's gate changed"]
got = named(done, "an open move fails, naming each question and gate gained, changed and lost since", "fail", *six)
check("with what puts it right", "take-board --put-back" in got["detail"] and "more)" not in got["detail"], got["detail"])
git("update-ref", "refs/remotes/origin/main", base)
move()
put({at("TD-004"): None})
three = commit("ledger: move the repo")
git("update-ref", "refs/remotes/origin/main", much)
got = named(three, "beside the row's other refusals, which it still counts", "fail", *six)
check("two of those shown", "held decision (Robin) at the base" in got["detail"] and "(+1 more)" in got["detail"], got["detail"])

# merged: against the commit it merged onto, never what landed later
git("checkout", "-q", "-f", "--detach", much)
put({p: moved_files.get(p) for p in done["files"] if p in moved_files or os.path.exists(p)})
onto = commit("ledger: move the repo", "merged")
git("update-ref", "refs/remotes/origin/main", onto["merge_sha"])
later({at("TD-040"): entry("TD-040", D, Q, log=[ADDED])}, on=onto["merge_sha"])
got = named(onto, "merged, each is a ⚠, and what landed after it is not named", "pass", *six)
check("each with its mark", got["detail"].count("⚠ " + SINCE) == len(six), got["detail"])
merged = {**done, "state": "merged"}
check("merged with nothing since, it has no ⚠", "⚠" not in rowed("gates", merged)["detail"], rowed("gates", merged))

# rebased, with nothing carried over again; then put back and moved again
git("update-ref", "refs/remotes/origin/main", asked_since)
fresh()
git("cherry-pick", done["head_sha"])
rebased = commit("ledger: move the repo")
check("the rebased move's base is the default branch", git("merge-base", "origin/main", rebased["head_sha"]) == asked_since)
named(rebased, "a rebase that carried nothing over again still fails", "fail", f"board item {ADDED_ITEM} added", "TD-001's gate added")
trees = {}
for name, sha in (("then", base), ("now", asked_since)):
    trees[name] = os.path.join(tmp, name)
    os.mkdir(trees[name])
    subprocess.run(f'git archive {sha} docs | tar -x -C "{trees[name]}"', shell=True, check=True)
put(LBL.plan_put_back(LBL.Ledger.open("docs/ledger"), BOARD, commit=asked_since, repo="o/mover", **trees).changes)
put(LBL.plan_migrate_body(LBL.Ledger.open("docs/ledger"), board=BOARD).changes)
again = LBL.plan_take_board(LBL.Ledger.open("docs/ledger"), BOARD)
put(again.changes)
check("take-board has nothing left to settle", not again.info["listed"], again.info)
fixed = commit("ledger: move the repo")
expect("put back and moved again, it passes", "gates", fixed, "pass", "every person's gate removed is accounted for")

# what is no question or gate
git("update-ref", "refs/remotes/origin/main", base)
stamp = f"Swept: {TODAY} (h, quick)\n"
later(item("fyi", text="The cache is cold"), {f"{BOARD}/README.md": f"# Board\n\nLedgerboard: 3\n{LINES}{stamp}"},
                   edited("TD-001", ("Do the work.", "Do all of it."), log=["looked at"]))
expect("a move passes where only a note, a stamp and an entry's text came since", "gates", done, "pass")
later({f"{BOARD}/README.md": f"# Board\n\nLedgerboard: 3\n{LINES.replace('Robin', 'Lee')}"})
named(done, "and fails where the board's People: did", "fail", "the board's `People:` line changed")

# the commit the line names
git("update-ref", "refs/remotes/origin/main", base)
for what, value, status, words in (
        ("a commit beside the base", asked_since, "fail", "neither this pull request's base nor behind it"),
        ("one of the move's own", done["head_sha"], "fail", "neither this pull request's base nor behind it"),
        ("a branch's name", "main", "fail", "names no commit"),
        ("one git does not have", "0123456789" * 4, "unknown", "is not in this clone")):
    p = moved_but({"docs/ledger/README.md": grants.replace(base, value)})
    expect(f"a move whose Moved from: names {what}: {status}", "gates", p, status, words)
gone_commit = p
expect("the last one merged is a ⚠", "gates", {**gone_commit, "state": "merged"}, "pass", "⚠ not checked:", "is not in this clone")
older = git("rev-parse", f"{base}^")   # before the three questions
named(moved_but({"docs/ledger/README.md": grants.replace(base, older)}), "one behind the base is compared with", "fail",
      *(f"board item {i} added" for i in sorted(ids.values())))

# a pull request from before the move, and a fetch the row makes itself
stale = pr({at("TD-001"): entry("TD-001", body="More.")}, title="TD-001: x")
stale_board = pr(item("fyi", text="A note"), title="TD-001: x")
code = pr(OTHER, title="TD-001: x")
expect("below 4 at both ends, a repo that has not moved passes it", "gates", stale, "pass", "every decision gate")
origin = os.path.join(tmp, "mover.git")
git("init", "-q", "--bare", "-b", "main", origin)
git("remote", "set-url", "origin", origin)


def lands(sha):
    """``sha`` on origin alone: the clone still has the old default branch, and has not fetched in this run."""
    git("push", "-q", "-f", origin, f"{sha}:refs/heads/main")
    git("update-ref", "refs/remotes/origin/main", base)
    C._FETCHED, C._UNFETCHED = set(), {}


for what, p in (("the ledger", stale), ("the board", stale_board)):
    lands(done["head_sha"])
    expect(f"one that changes {what} fails once the repo has moved", "gates", p, "fail", "this repo has moved: rebase")
    check("citing no rule of a gate's", "lifted by its person" not in rowed("gates", p)["detail"])
expect("one that changes neither does not", "gates", code, "na")
expect("nor does a merged one", "gates", {**stale, "state": "merged"}, "pass")
lands(much)
named(done, "a move is judged by the default branch the row fetched", "fail", *six)
lands(asked_since)
expect("the fetch comes before the merge-base: a move from a commit the clone's default branch is behind passes", "gates", fixed, "pass")


class Unread(C._DocsTree):
    """The default branch's tree where git lists its files and gives no text of them."""
    def __init__(self, root, sha):
        super().__init__(root, sha)
        self._read = (lambda _: None) if sha == "origin/main" else self._read


real, C._DocsTree = C._DocsTree, Unread
for what, p in (("a move", done), ("a pull request below 4", stale)):
    expect(f"{what}: a default branch whose files cannot be read is not taken for one with none", "gates", p, "unknown", "git cannot read docs/", "at origin/main")
C._DocsTree = real
lands(base)
expect("and passes where the fetch brings nothing", "gates", done, "pass")

git("remote", "set-url", "origin", os.path.join(tmp, "nowhere.git"))
C._FETCHED, C._UNFETCHED = set(), {}
for what, p in (("a move", done), ("a change of the ledger below 4", stale), ("a change of the board below 4", stale_board)):
    expect(f"{what} reads unknown where the fetch fails, another row's before it too", "gates", p, "unknown", "git fetch origin failed")
expect("a pull request that changes neither says nothing of it", "gates", code, "na")
got = rowed("gates", {**done, "state": "merged"})
check("nor does a merged move, which needs no fetch", got["status"] == "pass" and "⚠" not in got["detail"], got)
git("update-ref", "refs/remotes/origin/main", done["head_sha"])
own = pr(edited("TD-001", ("Do the work.", "Do it all.")))
expect("once moved, one whose fetch fails is not passed either: a gate newer than the clone may be the one dropped (TD-501)", "gates", own, "unknown", "git fetch origin failed")
git("remote", "set-url", "origin", origin)
lands(done["head_sha"])
expect("... and with a fetch it is judged by its own change", "gates", own, "pass", "every person's gate")

# a v1 ledger, one file with no README.md, has not moved
V1 = "# Ledger\n\n" + entry("TD-001")
repo("v1", {"docs/technical_debt.md": V1})
expect("a pull request on a v1 ledger passes as before", "gates", pr({"docs/technical_debt.md": V1 + "\nMore.\n"}), "pass", "every decision gate")
expect("a move from one is a move", "gates", pr({"docs/technical_debt.md": None, "docs/ledger/README.md": README.replace("Live ref:", "Moved from: main\nLive ref:"),
                                                at("TD-001"): entry("TD-001")}), "fail", "`Moved from: main` names no commit")

# a first ledger that declares 4 was moved from nothing
repo("first", {"src.txt": "code\n"})
first_ledger = pr({"docs/ledger/README.md": README, at("TD-001"): entry("TD-001")})
expect("a first ledger at 4 passes with no Moved from: line", "gates", first_ledger, "pass")
C._UNFETCHED[os.getcwd()] = "no route"
expect("... and is unknown where the fetch fails, as any other", "gates", first_ledger, "unknown", "no route")

# --- 10. a submodule moved beside a person's write, where .gitmodules says to ignore it
repo("subs", {**{k: v for k, v in BASE.items() if isinstance(v, str)}, ".gitmodules": '[submodule "sub"]\n\tpath = sub\n\turl = ./sub\n\tignore = all\n'})
first_commit = git("rev-parse", "HEAD")
git("update-index", "--add", "--cacheinfo", f"160000,{first_commit},sub")
git("commit", "-qm", "sub")
git("update-ref", "refs/remotes/origin/main", "HEAD")
git("update-index", "--cacheinfo", f"160000,{git('rev-parse', 'HEAD')},sub")
put(yes.changes)
git("add", at("TD-002"))
git("commit", "-qm", P("answer TD-002"))
sha = git("rev-parse", "HEAD")
both_ways = {"number": 5, "ref": "#5", "state": "open", "head_sha": sha, "files": [at("TD-002")], "title": P("answer TD-002"), "created_at": NOW.isoformat()}
expect("a submodule moved beside it, ignored by .gitmodules: review", "review", both_ways, "fail", "sub ")

# --- 11. a moved repo takes its board out (TD-486, cadence.md §3.4.10)
D, STUB_AT = "docs/user_attention", "docs/user_attention.md"
note = LB.item_file("**The disk was full.** It is not now.", None, OLD, None, None, None, kind="fyi")
shut = LB.edit_item(note, "done", today=NOW.date(), why="read")
IDS = [f"{OLD}-0000000{n}" for n in (1, 2, 3)]
OPEN_AT = f"{D}/{LB.item_path(IDS[2])}"
SHUT_AT = [f"{D}/{LB.item_path(i, TODAY)}" for i in IDS[:2]]
KEPT = {"docs/ledger/README.md": README, at("TD-001"): entry("TD-001"), STUB_AT: LB.board_stub("Board", "user_attention"),
        f"{D}/README.md": "# Board\n\nLedgerboard: 3\n", **dict.fromkeys(SHUT_AT, shut)}
UNMOVED = README.replace("Ledgerboard: 4", "Ledgerboard: 2")
assert UNMOVED != README


def out(files, but=()):
    """The change that takes out every board file of ``files``, but those of ``but``."""
    return {p: None for p in files if C.board_path(p) and p not in but}


repo("board-out", KEPT)
whole = pr(out(KEPT))
expect("a moved repo's board with closed items, taken out whole, passes the board row", "board", whole, "pass", "2 closed one(s)")
expect("and the gates row", "gates", whole, "pass")
expect("and the person row", "person", whole, "na")
expect("and once merged", "board", pr(out(KEPT), state="merged"), "pass", "takes its board out whole")
expect("... and where the code host lists one of its files alone", "board", {**whole, "files": [STUB_AT]}, "pass", "2 closed one(s)")
expect("one closed item left in the archive: the other is deleted", "board", pr(out(KEPT, SHUT_AT[:1])), "fail", SHUT_AT[1].removeprefix(D + "/"), "archived item deleted")
expect("the README.md left: both are", "board", pr(out(KEPT, [f"{D}/README.md"])), "fail", "archived item deleted")
expect("the stub left: it is named", "board", pr(out(KEPT, [STUB_AT])), "fail", f"{STUB_AT} is left")
expect("a file of no reader's left under the board: the items are deleted", "board", pr({**out(KEPT), f"{D}/archive/kept.txt": "x\n"}), "fail", "kept.txt")
expect("a pull request that takes the move back with it fails", "board", pr({**out(KEPT), "docs/ledger/README.md": UNMOVED}), "fail", "archived item deleted")
repo("board-out-open", {**KEPT, OPEN_AT: note})
expect("one with an open item fails", "board", pr(out({**KEPT, OPEN_AT: note})), "fail", IDS[2], "board_edit.py done")
repo("board-out-unread", {**KEPT, f"{D}/a-question.md": note})
expect("one with a file that may be an open item fails", "board", pr(out({**KEPT, f"{D}/a-question.md": note})), "fail", "a-question.md")
for where, what in ((f"{D}/later/{IDS[2]}.md", "in a directory no reader reads"), (f"{D}/archive/{IDS[2]}.md", "directly in the archive"),
                    (f"{D}/{IDS[0]}.md", "open beside its archived copy")):
    files = {**KEPT, where: note}
    repo("board-out-stray-" + what.split()[0], files)
    expect(f"one with an item {what} fails", "board", pr(out(files)), "fail", where)
files = {**KEPT, OPEN_AT: shut}
repo("board-out-closed-in-place", files)
expect("an item closed by hand where it lay, which no writer moves, goes with the board", "board", pr(out(files)), "pass", "3 closed one(s)")
files = {**KEPT, f"{D}/archive/{TODAY[:7]}/notes.md": "words\n"}
repo("board-out-notes", files)
expect("a file that is no item: the row says to move it out", "board", pr(out(files)), "fail", "notes.md", "git mv")
files = {"docs/ledger/README.md": README, at("TD-001"): entry("TD-001"), STUB_AT: f"# Board\n\nLedgerboard: 2\n\n- [ ] ({OLD}) Turn the key. Due: {TODAY}.\n"}
repo("board-out-one-file", files)
gone_file = rowed("board", pr(out(files)))
check("a one-file board with an open item never passes", gone_file["status"] != "pass", gone_file)
V2_ARCHIVE = "docs/user_attention_archive.md"
repo("board-out-v2-archive", {**KEPT, V2_ARCHIVE: "# Archive\n"})
expect("an old one-file board's archive left: it is named", "board", pr(out(KEPT)), "fail", f"{V2_ARCHIVE} is left")
expect("... and taken out too, it passes", "board", pr(out({**KEPT, V2_ARCHIVE: ""})), "pass")
repo("board-out-link", KEPT)
fresh()
put(out(KEPT))
git("add", "-A")
if os.path.isdir(D):   # put() leaves the empty directories
    for at_dir, _, _ in os.walk(D, topdown=False):
        os.rmdir(at_dir)
os.symlink("ledger", D)
expect("a link put at the board's path is no board taken out", "board", commit("x"), "fail", "archived item deleted")
repo("board-out-behind", KEPT)
behind = pr(out(KEPT))
git("checkout", "-q", "-f", "--detach", "origin/main")
put({OPEN_AT: note})
publish("a note")
expect("a note that came to the default branch since fails the open one", "board", behind, "fail", OPEN_AT, "rebase")
expect("... and a merged one is not held to what came after it", "board", {**behind, "state": "merged"}, "pass")
C._UNFETCHED[os.getcwd()] = "no route"
try:
    said = rowed("board", behind)
except C.Unreadable as e:
    said = str(e)
check("and where the default branch cannot be fetched nothing passes", "was not read" in str(said), said)
repo("board-out-unlisted", KEPT)
unlisted, real_git = pr(out(KEPT)), C.git
C.git = lambda args, **kw: None if {"ls-tree", unlisted["head_sha"], C.BOARD_STUB, C.BOARD_DIR} <= set(args) else real_git(args, **kw)
try:
    said = rowed("board", unlisted)
except C.Unreadable as e:
    said = str(e)
finally:
    C.git = real_git
check("a board git cannot list is never one taken out", "cannot list" in str(said), said)
repo("board-out-unmoved", {**KEPT, "docs/ledger/README.md": UNMOVED})
expect("a repo that has not moved may not", "board", pr(out(KEPT)), "fail", "archived item deleted")
expect("nor in the pull request that moves it", "board", pr({**out(KEPT), "docs/ledger/README.md": README}), "fail", "archived item deleted")

print(f"test_moved_rows.sh: {passed} passed, {failed} failed")
sys.exit(failed > 0)
PY
