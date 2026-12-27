#!/usr/bin/env bash
# TD-395: the cadence check in a moved repo, one whose ledger declares `Ledgerboard: 4` at the PR's base, so that what
# needs the person is on its entries and no board item stands beside it: the `gates` row, the review row's
# `person-write` carve-out (check_cadence.py row_person_write_pr), the `person`, `reach` and `board` rows, and the PR that
# moves a repo. Every write is made by ledgerboard's own planners, then landed as a commit the rows read.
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
    C._FETCHED = {root}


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
writes = {
    f"notes {NOTE_ID}": shut_note,
    "left-answer TD-001": LBL.plan_left_answer(led(), "Pat", FILE, "No", about="TD-001"),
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
expect("a file that is no text beside it: review", "review", pr(yes, {"pic.bin": b"\xff\x00"}, title=P("answer TD-002")), "fail")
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

print(f"test_moved_rows.sh: {passed} passed, {failed} failed")
sys.exit(failed > 0)
PY
