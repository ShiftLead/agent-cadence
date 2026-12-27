#!/usr/bin/env bash
# TD-288 (TD-281's design, docs/plans/2026-11-17-design-round-endings.md rules 1-9): review_stats.py
# --verdict and --after-round. The fixtures are the spec for the edges: one per row of rule 6's table,
# one per test of rule 9's *What --verdict prints at 3*, and the Consequences' list. Offline: one fixture
# repo in a temp dir; HOME/XDG_CONFIG_HOME/AGENT_CADENCE_REG_DIR are temp dirs.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR"
unset CADENCE_DESIGN_ROUNDS CADENCE_DESIGN_ROUNDS_WIDE CADENCE_DESIGN_HOLD_ROUNDS

python3 - "$DC/files/scripts/review_stats.py" "$TMP" <<'PY'
import json, os, subprocess, sys
from pathlib import Path

RS, TMP = sys.argv[1], Path(sys.argv[2])
PASS = FAIL = 0
N = [0]


def ok(name):
    global PASS
    PASS += 1
    print("PASS: " + name)


def bad(name, why):
    global FAIL
    FAIL += 1
    print(f"FAIL: {name}: {why}")


class Rec:
    """A review record built row by row: each row is (round, role, findings); a finding is (class, status)."""

    def __init__(self, cls="in-repo"):
        self.cls, self.rows, self.head = cls, [], {}

    def row(self, rnd, role, *finds):
        self.rows.append((rnd, role, finds))
        return self

    def rounds(self, *counts, start=1, reopen=()):
        """One design review per round, raising that round's count of build-changing findings (applied);
        a round in ``reopen`` marks its first finding `reopens F1` inside an applied status."""
        for i, n in enumerate(counts, start):
            finds = [("build-changing", "applied: fixed (reopens F1)" if (i in reopen and k == 0) else "applied")
                     for k in range(n)]
            self.row(i, "design", *finds)
        return self

    def text(self, decided="pending"):
        h = {"Design": "docs/plans/x.md", "Class": self.cls, "Decided": decided, "Source": "rounds", **self.head}
        out = ["# Review record: x", ""] + [f"**{k}:** {v}" for k, v in h.items() if v is not None] + [""]
        out += ["| review | round | role | model | tokens | date |", "|---|---|---|---|---|---|"]
        fl, f = [], 0
        for i, (rnd, role, finds) in enumerate(self.rows, 1):
            out.append(f"| R{i} | {rnd} | {role} | m | 1 | x |")
            for cls, status in finds:
                f += 1
                by = "person" if cls.startswith("person:") else f"R{i}"
                fl.append(f"| F{f} | {rnd} | {by} | t | x | {cls.removeprefix('person:')} | {status} |")
        out += ["", "| id | round | by | topic | finding | class | status |", "|---|---|---|---|---|---|---|"] + fl
        return "\n".join(out) + "\n"


def run(rec, after=False, decided="pending", gate=False, toml="", entry=True, extra=()):
    """Write a fresh repo holding TD-1's record and entry; return (rc, stdout, stderr, json-or-None)."""
    N[0] += 1
    root = TMP / f"r{N[0]}"
    (root / "docs/reviews").mkdir(parents=True)
    (root / "docs/ledger").mkdir(parents=True)
    subprocess.run(["git", "init", "-q", str(root)], check=True)
    if toml:
        (root / "docs/cadence.toml").write_text(toml)
    if entry:
        (root / "docs/ledger/TD-001.md").write_text(
            "## TD-001: a design\n\n**Priority:** Low\n**Type:** feature\n**Added:** 2026-01-01\n**Status:** Open\n"
            + ("**Blocked by:** decision (someone)\n" if gate else "") + "\n**Why:** y\n")
    (root / "docs/reviews/TD-001.md").write_text(rec if isinstance(rec, str) else rec.text(decided))
    args = ["python3", RS, "--verdict", "TD-1", "--repo", str(root)] + (["--after-round"] if after else []) + list(extra)
    p = subprocess.run(args, capture_output=True, text=True)
    pj = subprocess.run(args + ["--json"], capture_output=True, text=True)
    try:
        j = json.loads(pj.stdout)
    except ValueError:
        j = None
    return p.returncode, p.stdout, p.stderr, j


def expect(name, rec, want, **kw):
    rc, out, err, j = run(rec, **kw)
    last = out.strip().splitlines()[-1] if out.strip() else ""
    if rc == 0 and last == f"next: {want}" and j and j["next"] == want:
        ok(name)
        return j, err
    bad(name, f"rc={rc} last={last!r} err={err.strip()!r}")
    return j, err


def judged(rec, verdict="Go", outcome="CONFIRM", reach="routine", mark="routine"):
    """The rows' end: a closing fact-check (clean) and one judge row whose line is in Verdict:."""
    last = max(r[0] for r in rec.rows)
    rec.row(last, "fact-check")
    rec.row(last, "judge")
    rec.head["Verdict"] = f"{verdict} (R{len(rec.rows)}) · cadence-judge: {outcome} · reach {reach} · a reason"
    if mark is not None:
        rec.head["Reach"] = f"{mark} — a reason"
    return rec


# --- --after-round (rule 9 step 1)
expect("1 after-round: a round that raised a build-changing finding, within the cap: continue", Rec().rounds(2), "continue", after=True)
expect("1b after-round: a clean round (the stop rule): end", Rec().rounds(2, 0), "end", after=True)
expect("1c after-round: the cap's round, still raising: end", Rec().rounds(4, 3, 2, 1), "end", after=True)
expect("1d after-round: N reopen rounds: hold", Rec().rounds(4, 3, 2, start=1, reopen=(1, 2, 3)), "hold", after=True)
expect("1e after-round: the last N counts not falling: hold", Rec().rounds(1, 2, 2), "hold", after=True)
expect("1f after-round: fewer than N rounds is never not falling: continue", Rec().rounds(1, 2), "continue", after=True)
expect("1g after-round: hold over end on a clean round that trips the Hold rule",
       Rec().rounds(5, 4, 3, 2, 0, reopen=(2, 3, 4)), "hold", after=True)
expect("1h after-round: hold over end on a cap round that trips the Hold rule",
       Rec().rounds(4, 3, 2, 1, reopen=(2, 3, 4)), "hold", after=True)
r = Rec().rounds(1, 1, 2)
r.head["Holds"] = "1"
expect("1i after-round: no Hold check before the Nth round since the last Hold", r, "continue", after=True)
r = Rec().rounds(3, 2)
r.head["Bought"] = "1"
expect("1j after-round: the bought round ends the rounds: end", r, "end", after=True)
r = Rec().rounds(1, 2, 2)
r.head["Bought"] = "2"
expect("1k after-round: a bought round that also trips the Hold rule: end", r, "end", after=True)
expect("1l after-round: design-hold-rounds = 2 holds on two not-falling rounds", Rec().rounds(1, 1), "hold", after=True,
       toml="design-hold-rounds = 2\n")

# --- rule 2's verdict table, through --verdict
expect("2 a clean last round, nothing unread, no judge yet: judge", Rec().rounds(2, 0), "judge")
expect("2b a build-changing finding unread, no closing read: closing-read", Rec().rounds(2, 0).row(2, "fact-check", ("build-changing", "applied")), "closing-read")
r = Rec().rounds(2, 0).row(2, "fact-check", ("build-changing", "applied")).row(2, "closing-read", ("build-changing", "applied"))
j, _ = expect("2c a closing read raised one: One more round, within the cap: round", r, "round")
if j and j["verdict"] == "One more round" and j["unread_build_changing"] == ["F4"]:
    ok("2d the One more round names the closing read's finding as unread")
else:
    bad("2d", j)
r = Rec().rounds(4, 3, 2, 1).row(4, "fact-check").row(4, "closing-read", ("build-changing", "applied"))
expect("2e One more round past the cap: item", r, "item")
r = Rec().rounds(2, 0).row(2, "fact-check", ("build-changing", "applied")).row(2, "closing-read")
expect("2f the closing read reads the closing fact-check's fix: Go, judge", r, "judge")
r = Rec().rounds(2, 1)
r.rows[-1] = (2, "design", (("build-changing", "rejected: not so"),))
expect("2g a rejected build-changing finding is unread: closing-read", r, "closing-read")
r = Rec().rounds(2, 0).row(2, "fact-check", ("person:build-changing", "applied"))
expect("2h a finding the person raises is never unread: judge", r, "judge")
j, _ = expect("2i Hold: N reopen rounds (reopens inside an applied status): judge", Rec("wide").rounds(4, 3, 2, 1, reopen=(2, 3, 4)), "judge")
if j and j["verdict"] == "Hold" and j["reopen_rounds"] == [2, 3, 4]:
    ok("2j the reopen rounds are counted from the status's text")
else:
    bad("2j", j)

# --- rule 6's table, the judge's line applied
expect("6a CONFIRM, routine Go, no gate: go", judged(Rec().rounds(2, 0)), "go")
expect("6b CONFIRM, routine Go, the entry gated: item", judged(Rec().rounds(2, 0)), "item", gate=True)
expect("6c RAISE: item", judged(Rec().rounds(2, 0), outcome="RAISE"), "item")
expect("6d CONFIRM, far-reaching by the mark: item", judged(Rec().rounds(2, 0), mark="far-reaching"), "item")
expect("6e CONFIRM, far-reaching by the judge's reading: item", judged(Rec().rounds(2, 0), reach="far-reaching"), "item")
expect("6f CONFIRM on a first Hold, routine: revise",
       judged(Rec("wide").rounds(4, 3, 2, 1, reopen=(2, 3, 4)), verdict="Hold"), "revise")
r = judged(Rec("wide").rounds(9, 4, 3, 2, 1, reopen=(3, 4, 5)), verdict="Hold")
r.head["Holds"] = "1"
expect("6g CONFIRM on a second Hold (Holds names an earlier round): item", r, "item")
j, err = expect("6h no Reach: line — a routine CONFIRM of Go reads far-reaching: item", judged(Rec().rounds(2, 0), mark=None), "item")
if "no Reach: line" in err:
    ok("6i ... with a warning")
else:
    bad("6i", err)
expect("6j the judge's line judged another verdict: judge", judged(Rec().rounds(2, 0), verdict="Hold"), "judge")
r = judged(Rec().rounds(2, 0))
r.row(2, "fact-check")
expect("6k a row recorded after the judge's: its line no longer applies: judge", r, "judge")
r = judged(Rec().rounds(2, 0))
r.row(2, "judge")
expect("6l two judge rows on one verdict: item", r, "item")
r = Rec().rounds(2, 0).row(2, "fact-check").row(2, "judge")
r.head["Verdict"] = "none"
expect("6m a judge row with no valid line is a spent run: judge again", r, "judge")
r.row(2, "judge")
expect("6n ... and the next makes two: item", r, "item")
expect("6o a cap ending with a non-zero last round, counted Go: item, no judge", Rec().rounds(4, 3, 2, 1).row(4, "fact-check").row(4, "closing-read"), "item")
expect("6p ... and counted Hold: item", Rec().rounds(4, 3, 2, 1, reopen=(2, 3, 4)), "item")
r = Rec().rounds(2, 0, 0, 0)
r.head["Holds"] = "2"
judged(r)
expect("6q a routine Go after an item's Hold, the entry still gated: item", r, "item", gate=True)

# --- rule 9's guards
r = Rec().rounds(4, 3, 2, 0, reopen=(2, 3, 4))
r.head["Holds"] = "4"
expect("9a a rerun after step 8 (Holds names the last round): revise", r, "revise")
r.row(5, "fact-check")
expect("9b a Hold at 4 with only a round-5 fact-check row: revise", r, "revise")
r = Rec().rounds(3, 2, 1)
r.head["Bought"] = "3"
r.row(4, "fact-check")
expect("9c Bought: 3 with only a round-4 fact-check row: round", r, "round")
r = Rec().rounds(3, 2, 1, 0)
r.head["Bought"] = "3"
expect("9d the rounds ended after a bought round, counted Go: item (no closing read, no judge)", r, "item")
r = Rec().rounds(3, 2, 1, 1).row(4, "fact-check", ("build-changing", "applied"))
r.head["Bought"] = "3"
j, _ = expect("9e ... counted Closing read: item", r, "item")
if j and j["verdict"] == "Closing read":
    ok("9f ... the counted verdict is still Closing read")
else:
    bad("9f", j)
r = Rec().rounds(1, 2, 2)
r.head["Bought"] = "2"
j, _ = expect("9g ... counted Hold: item", r, "item")
r = Rec().rounds(5, 4, 3, 2, 1)
r.head["Bought"] = "2, 4"
expect("9h two bought rounds, the last one counts: item", r, "item")
r = Rec().rounds(5, 4, 3, 2)
r.head["Bought"] = "2, 4"
expect("9i ... while the last bought round has not run: round", r, "round")
r = Rec().rounds(3, 2, 1)
r.head.update(Bought="2", Holds="3")
expect("9j a person's Hold after a bought round: revise, not item", r, "revise")
r = Rec().rounds(3, 2, 1, 2)
r.head.update(Bought="2", Holds="3")
expect("9m a bought round before a later Hold no longer ends the revision's rounds: closing-read", r, "closing-read")
j, _ = expect("9n three clean rounds are not 'not falling' (the last count must be non-zero): Go, judge", Rec().rounds(0, 0, 0), "judge")
if j and j["verdict"] == "Go" and not j["not_falling"]:
    ok("9o ... the counted verdict is Go")
else:
    bad("9o", j)
r = Rec().rounds(3, 2)
r.head["Holds"] = "2"
expect("9p after-round, a Hold standing on the last round: revise, as --verdict", r, "revise", after=True)
r = Rec().rounds(2, 1)
r.head["Bought"] = "2"
expect("9q after-round, a bought round not yet run: round, as --verdict", r, "round", after=True)
r = Rec().rounds(2, 0)
r.head["Holds"] = "2025-11-01"
_, err = expect("9r a Holds: that is not a list of rounds is read by its numbers", r, "judge")
if "Holds: '2025-11-01' is neither none nor a list of rounds" in err:
    ok("9s ... with a warning")
else:
    bad("9s", err)
_, err = expect("9t a pending record with no Reach: warns on any step", Rec().rounds(2, 0), "judge")
if "no Reach: line" in err:
    ok("9u ... before any judge runs")
else:
    bad("9u", err)
expect("9k a record lacking Holds, Bought, Verdict, Go by: read as none, pending: judge", Rec().rounds(2, 0), "judge")
expect("9l Holds: none reads as no Hold", (lambda r: (r.head.update(Holds="none", Bought="none"), r)[1])(Rec().rounds(2, 0)), "judge")

# --- TD-356: rounds start at 1, so a 0 in Bought: or Holds: is left out, with a warning, and reads as none does
CURE = "rounds start at 1; for no round write none"


def zero(name, make, line, want, value="0", like="none", says=CURE, also=(), **kw):
    """``line`` set to ``value`` gives every count and the next step that ``like`` gives, and warns with ``says``;
    ``like``, and each value in ``also``, gives the same with no such warning."""
    got = {}
    for v in (like, value, *also):
        r = make()
        r.head[line] = v
        j, err = expect(f"{name}, {line}: {v!r}", r, want, **kw)
        got[v] = ({k: x for k, x in j.items() if k != "warnings"} if j else None, [ln for ln in err.split("\n") if f"{line}:" in ln])
    lines = got.pop(value)
    if lines[0] and all(g == (lines[0], []) for g in got.values()) and len(lines[1]) == 1 and f"{line}: {value!r}" in lines[1][0] and says in lines[1][0]:
        ok(f"{name}, {line}: {value!r} counts as {like!r} does, and it alone warns")
    else:
        bad(f"{name}, {line}: {value!r}", (lines, got))


def unread():
    return Rec().rounds(2, 0).row(2, "fact-check", ("build-changing", "applied"))


def held():
    return judged(Rec().rounds(4, 3, 2, 1, 0, reopen=(2, 3, 4)), verdict="Hold")


ZERO = (("zero a a closing read that raised a build-changing finding, within the cap", lambda: unread().row(2, "closing-read", ("build-changing", "applied")), "round", {}),
        ("zero b two rounds, the last one clean", lambda: Rec().rounds(2, 0), "judge", {}),
        ("zero c a judge's confirmed Go on a routine design", lambda: judged(Rec().rounds(2, 0)), "go", {}),
        ("zero d an unread build-changing finding", unread, "closing-read", {}),
        ("zero e after-round, a finding just raised", lambda: Rec().rounds(2), "continue", {"after": True}),
        ("zero f after-round, a counted Hold", lambda: Rec().rounds(1, 2, 2), "hold", {"after": True}),
        ("zero g a judge's confirmed first Hold", held, "revise", {"toml": "design-rounds = 6\n"}))
for name, make, want, kw in ZERO:
    for line in ("Bought", "Holds"):
        zero(name, make, line, want, also=("", None) if name.startswith("zero b") else (), **kw)   # None: no such line
zero("zero h a 0 beside a round", lambda: Rec().rounds(5, 4, 3, 2), "Bought", "round", value="0, 4", like="4")
zero("zero i a 0 beside a round", lambda: Rec().rounds(5, 4, 3, 2), "Holds", "revise", value="0, 4", like="4")
zero("zero j a 0 in another form", lambda: Rec().rounds(2, 0), "Bought", "judge", value="0 (none)", says="read as []")

# --- the cap
j, _ = expect("cap a wide design's 5th of 6 rounds, One more round: round",
              Rec("wide").rounds(6, 5, 4, 3, 2).row(5, "closing-read", ("build-changing", "applied")), "round")
expect("cap b ... its 6th: item", Rec("wide").rounds(7, 6, 5, 4, 3, 2).row(6, "closing-read", ("build-changing", "applied")), "item")
r = Rec().rounds(4, 3, 2, 1)
r.head["Bought"] = "3"
j, _ = expect("cap c a bought round counts toward the cap", r, "item")
if j and j["past_cap"]:
    ok("cap d ... past_cap is true at 4 rounds of 4, the bought one among them")
else:
    bad("cap d", j)
r = Rec("wide").rounds(9, 8, 7, 0, 6, 5, 4, 3, 2, 1)
r.head["Holds"] = "4"
_, _ = expect("cap e the cap counted from a Hold: round 10 of a Hold at 4 is past a cap of 6", r, "end", after=True)
r = Rec("wide").rounds(9, 8, 7, 0, 6, 5, 4, 3, 2)
r.head["Holds"] = "4"
expect("cap f ... round 9 is within it", r, "continue", after=True)

# --- decided, and what cannot be resolved
r = Rec().rounds(2, 0)
r.head["Go by"] = "someone"
expect("done a record decided by the person's Go: done", r, "done", decided="2026-01-02")
expect("done b ... from --after-round too", r, "done", decided="2026-01-02", after=True)
r = judged(Rec().rounds(2, 0))
r.head["Go by"] = "judge"
expect("done c a record decided by a routine Go: done", r, "done", decided="2026-01-02")
for name, kw, rec in (("exit an unknown entry", {"entry": False}, Rec().rounds(1)),
                      ("exit b a missing Class", {}, Rec().rounds(1).text().replace("**Class:** in-repo\n", "")),
                      ("exit c an unknown Class", {}, Rec().rounds(1).text().replace("**Class:** in-repo", "**Class:** big")),
                      ("exit d a Source: backfill record", {}, Rec().rounds(1).text().replace("**Source:** rounds", "**Source:** backfill"))):
    rc, out, err, _ = run(rec, **kw)
    if rc == 2 and "cannot count the verdict" in err and not out:
        ok(name + ": exit 2 naming the reason")
    else:
        bad(name, f"rc={rc} out={out!r} err={err!r}")

# --- what it reads
r = Rec().row(1, "design", ("build-changing", "applied")).row(1, "fact-check (closing)", ("build-changing", "applied")).row(2, "review")
j, err = expect("read a qualified fact-check is a fact-check, a free-form role a design review", r, "judge")
if j and j["fact_check_counts"] == {"1": 1, "2": 0} and j["counts"] == {"1": 1, "2": 0} and "'review' read as design" in err:
    ok("read b ... counted apart, and the free-form role warned")
else:
    bad("read b", (j, err))
r = Rec().rounds(2, 0)
r.head["Go by"] = "judge"
_, err = expect("read c Go by: judge with no judge row", r, "judge")
if "no judge row" in err:
    ok("read d ... warns")
else:
    bad("read d", err)

# --- TD-293: the tables are read by their headers' names, never by position
def widen(text):
    """The findings table with a mechanism column after topic (cadence.md §4.8's old prose, read as eight)."""
    out = []
    for line in text.split("\n"):
        c = line.split("|")
        if line.startswith("| id |"):
            line = line.replace("| topic |", "| topic | mechanism |")
        elif line.startswith("|---|---|---|---|---|---|---|"):
            line = "|---" * 8 + "|"
        elif line.startswith("| F") and len(c) == 9:
            line = "|".join(c[:5] + [" a mechanism "] + c[5:])
        out.append(line)
    return "\n".join(out)


def reorder(text):
    """Both tables with their columns in another order: status first after id, model last."""
    out = []
    for line in text.split("\n"):
        c = line.split("|")
        if line.startswith("| id |") or line.startswith("| F"):
            line = "|".join([c[0], c[1], c[7]] + c[2:7] + [c[8]])
        elif line.startswith("| review |") or line.startswith("| R"):
            line = "|".join([c[0], c[1], c[2], c[3], c[5], c[6], c[4], c[7]])
        out.append(line)
    return "\n".join(out)


base = Rec().row(1, "design", ("build-changing", "applied"), ("minor", "applied")).row(1, "design", ("build-changing", "rejected: no")).row(2, "design", ("minor", "applied"))
j7, e7 = expect("hdr a the seven-column record: a judge reads the counted Go", base, "judge")
for name, text in (("hdr b an eight-column record (a mechanism column) counts the same", widen(base.text())),
                   ("hdr c a record with its columns reordered counts the same", reorder(base.text()))):
    rc, out, err, j = run(text)
    same = j7 and j and all(j[k] == j7[k] for k in ("counts", "fact_check_counts", "verdict", "next", "unread_build_changing", "unread_minor"))
    if rc == 0 and same and "unknown" not in err and "not read" not in err:
        ok(name)
    else:
        bad(name, f"rc={rc} err={err.strip()!r} j={j and {k: j[k] for k in ('counts', 'verdict', 'next')}}")
for name, text, col in (("hdr d a findings header with no class column", base.text().replace("| finding | class |", "| finding | label |"), "class"),
                        ("hdr e a findings header with no status column", base.text().replace("| class | status |", "| class | state |"), "status"),
                        ("hdr f a Reviews header with no role column", base.text().replace("| round | role |", "| round | kind |"), "role")):
    rc, out, err, _ = run(text)
    if rc == 2 and "cannot count the verdict" in err and f"has no {col} column" in err and not out:
        ok(name + ": refused, naming the column")
    else:
        bad(name, f"rc={rc} out={out!r} err={err!r}")

# --- TD-349: a pipe quoted in a finding, and a row that is not read
two = Rec().rounds(1, 1)
j0, _ = expect("pipe a two rounds with one applied build-changing finding each: closing-read", two, "closing-read")
esc = two.text().replace("| t | x |", "| t | `a \\| b` \\| c |")
j1, err = expect("pipe b the same with escaped pipes in the findings", esc, "closing-read")
if "\\|" in esc and j0 == j1 and not err.replace("review_stats.py: warning: no Reach: line — read as far-reaching", "").strip():
    ok("pipe c ... every count the same, no row warned of")
else:
    bad("pipe c", (j1, err))
plain = two.text()
F1, R1 = (next(ln for ln in plain.split("\n") if ln.startswith(f"| {i} |")) for i in ("F1", "R1"))
CUTS = (("opening", lambda r: r[2:]), ("closing", lambda r: r[:-2]), ("opening and closing", lambda r: r[2:-2]))
for name, text, says in (
        ("drop a a finding with an unescaped pipe", plain.replace("| F2 | 2 | R2 | t | x |", "| F2 | 2 | R2 | t | a | b |"), "F2 | 2 | R2 | t | a | b | build-changing | applied' not read: 8 cells where its header has 7"),
        ("drop b a finding with an extra cell last", plain.replace("| F2 | 2 | R2 | t | x | build-changing | applied |", "| F2 | 2 | R2 | t | x | build-changing | applied | y |"), "8 cells where its header has 7"),
        ("drop c a finding with a cell too few", plain.replace("| F2 | 2 | R2 | t | x |", "| F2 | 2 | R2 | t |"), "6 cells where its header has 7"),
        ("drop d a Reviews row with an extra cell", plain.replace("| R2 | 2 | design |", "| R2 | 2 | design | y |"), "7 cells where its header has 6"),
        ("drop e a Reviews row with no round", plain.replace("| R2 | 2 | design |", "| R2 | two | design |"), "Reviews row 'R2 | two"),
        # TD-364: a row with no opening or closing pipe, which GitHub renders as a row
        *((f"edge a a finding with no {w} pipe", plain.replace(F1, cut(F1)), f"findings row {cut(F1)!r} not read: it has no {w} |") for w, cut in CUTS),
        *((f"edge b a Reviews row with no {w} pipe", plain.replace(R1, cut(R1)), f"Reviews row {cut(R1)!r} not read: it has no {w} |") for w, cut in CUTS),
        ("edge c a finding whose last pipe is escaped", plain.replace(F1, F1[:-1] + "\\|"), "not read: it has no closing |"),
        ("edge d a finding whose comment closes on a later line", plain.replace(F1, F1 + " <!-- a\nnote -->"), f"findings row {F1 + ' <!-- a'!r} not read: it has no closing |")):
    for after in (False, True):
        rc, out, err, j = run(text, after=after)
        if text != plain and rc == 2 and not out and j is None and "cannot count the verdict" in err and says in err:
            ok(name + (" (--after-round)" if after else "") + ": exit 2 naming the row, no verdict")
        else:
            bad(name, f"after={after} rc={rc} out={out!r} err={err!r}")
    expect(name + ": a decided record answers done", text.replace("**Decided:** pending", "**Decided:** 2026-01-02"), "done")

# --- TD-364: the rows after one with no opening or closing pipe are read, and what ends a table still does
sys.path.insert(0, os.path.dirname(RS))
import review_stats as M  # noqa: E402


def ids(text):
    rec, _ = M.parse_record(text, "x", "r", 1)
    return [r["review"] for r in rec["reviews"]], [f["id"] for f in rec["findings"]], len(rec["dropped"]), len(rec["dropped_reviews"])


three = Rec().row(1, "design", ("minor", "applied"), ("build-changing", "open"), ("minor", "applied")).row(2, "design").row(3, "design").text()
F2, R2 = (next(ln for ln in three.split("\n") if ln.startswith(f"| {i} |")) for i in ("F2", "R2"))
R, F = ["R1", "R2", "R3"], ["F1", "F2", "F3"]
cases = [("the record whole", three, (R, F, 0, 0))]
for w, cut in CUTS:
    cases += [(f"a finding with no {w} pipe", three.replace(F2, cut(F2)), (R, ["F1", "F3"], 1, 0)),
              (f"a Reviews row with no {w} pipe", three.replace(R2, cut(R2)), (["R1", "R3"], F, 1, 1))]
cases += [("a blank line ends the table", three.replace(F2, F2 + "\n"), (R, ["F1", "F2"], 0, 0)),
          ("a line with no pipe ends it", three.replace(F2, F2 + "\na note"), (R, ["F1", "F2"], 0, 0)),
          ("a line whose only pipe is escaped ends it", three.replace(F2, F2 + "\na \\| note"), (R, ["F1", "F2"], 0, 0)),
          ("a comment that closes on a later line ends it at that line, its row named", three.replace(F2, F2 + " <!-- a\nnote -->"), (R, ["F1"], 1, 0))]
for name, text, want in cases:
    got = ids(text)
    ok(f"edge e {name}: the rows read") if got == want else bad(f"edge e {name}", got)

# --- TD-371: a table whose header has no opening or closing pipe refuses the record, a decided one too; what is no such header does not
HEADS = {n: next(ln for ln in three.split("\n") if ln.startswith(f"| {f} |")) for n, f in (("Reviews", "review"), ("findings", "id"))}
for table, h in HEADS.items():
    for w, cut in CUTS:
        for decided in ("pending", "2026-01-02"):
            rc, out, err, j = run(three.replace(h, cut(h)).replace("**Decided:** pending", f"**Decided:** {decided}"))
            name = f"header a the {table} header with no {w} pipe, Decided: {decided}"
            if rc == 2 and not out and j is None and f"the {table} table's header {cut(h)!r} has no {w} |" in err:
                ok(name + ": refused, naming it")
            else:
                bad(name, f"rc={rc} out={out!r} err={err!r}")
rc, out, err, j = run(three.replace("**Source:** rounds", "**Source:** odd").replace(HEADS["Reviews"], HEADS["Reviews"][:-2]).replace(HEADS["findings"], HEADS["findings"][2:]))
ok("header b both headers cut and another problem: each named") if rc == 2 and "'odd'" in err and "the Reviews table's" in err and "the findings table's" in err else bad("header b", (rc, err))
fh = HEADS["findings"]
bare = three.split(fh)[0]
for name, text, want in (
        ("no findings table at all", bare, (R, [], 0, 0)),
        ("a sentence that opens as a header, with no delimiter row under it", bare + "id | round, in words\n\nmore\n", (R, [], 0, 0)),
        ("... with a rule under it", bare + "id | round, in words\n---\n", (R, [], 0, 0)),
        ("a cut header in a comment", bare + f"<!--\n{fh[:-2]}\n|---|---|\n-->\n", (R, [], 0, 0)),
        ("a header whose only pipes are escaped", bare + "id \\| round\n|---|\n", (R, [], 0, 0))):
    got = ids(text)
    ok(f"header c {name}: read as clean") if got == want else bad(f"header c {name}", got)
for name, text in (("an escaped last pipe", three.replace(fh, fh[:-1] + "\\|")), ("a delimiter row with no outer pipes", three.replace(fh + "\n|---|---|---|---|---|---|---|", fh[2:-2] + "\n---|---|---|---|---|---|---")),
                   ("a whole table after it", three.replace(fh, fh[:-2]) + "\n" + fh + "\n|---|---|---|---|---|---|---|\n")):
    rec, probs = M.parse_record(text, "x", "r", 1)
    ok(f"header d {name}: refused") if rec is None and "the findings table's header" in probs[-1] else bad(f"header d {name}", probs)

# --- TD-354: a comment mark quoted in a finding is text; a real comment is still not read
three = (Rec().row(1, "design", ("minor", "applied"), ("build-changing", "open")).row(1, "closing-read", ("minor", "applied"))
         .row(2, "design", ("minor", "applied")).row(2, "design", ("build-changing", "applied"), ("minor", "applied")))
plain = three.text()
BLOCK = "\n<!-- tallies: x -->\n\n| in round | tokens |\n|---|---|\n| all | 5 |\n\n<!-- /tallies -->\n"
j0, _ = expect("mark a the record that quotes no mark", plain, "closing-read")
MARK = TMP / f"r{N[0]}"   # that run's repo, its record rewritten for each case below


def counted(text):
    """--verdict --json on ``text``, or None: one process a case, since the cases are many."""
    (MARK / "docs/reviews/TD-001.md").write_text(text)
    p = subprocess.run(["python3", RS, "--verdict", "TD-1", "--repo", str(MARK), "--json"], capture_output=True, text=True)
    return json.loads(p.stdout) if p.returncode == 0 else None


def finding(text, n, words):
    """Finding F<n>'s text cell, set to ``words``."""
    out = [ln.replace("| t | x |", f"| t | {words} |") if ln.startswith(f"| F{n} |") else ln for ln in text.split("\n")]
    assert "\n".join(out) != text, n
    return "\n".join(out)


def same(name, text):
    """``text`` gives what the plain record gives, its warnings too."""
    assert text != plain, name
    j = counted(text)
    if j0 and j == j0:
        ok(name)
    else:
        bad(name, j and {k: j[k] for k in ("counts", "verdict", "next", "warnings")})


for form, o, c in (("in a code span", "`<!--`", "`-->`"), ("bare", "<!--", "-->")):
    for name, text in (("in one cell", finding(plain, 4, f"a {o} b {c} d")),
                       ("the opening mark alone", finding(plain, 1, f"a {o} b")),
                       ("the closing mark alone", finding(plain, 1, f"a {c} b")),
                       ("in two cells of one row", finding(plain, 1, f"a {o} b").replace("| minor | applied |", f"| minor | applied {c} |", 1)),
                       ("in different rows", finding(finding(plain, 1, f"a {o} b"), 3, f"a {c} b"))):
        same(f"mark b {form}, {name}: the same", text)
        j = counted(text + BLOCK)
        if j and {**j, "warnings": 0} == {**j0, "warnings": 0} and "tallies are not" in j["warnings"][-1]:   # BLOCK's counts are made up
            ok(f"mark b2 {form}, {name}, with a tallies block below: the same")
        else:
            bad(f"mark b2 {form}, {name}", j and {k: j[k] for k in ("counts", "verdict", "next", "warnings")})
F2 = "| F2 | 1 | R1 | t | x | build-changing | open |"
assert F2 in plain
extra = "| F9 | 2 | R1 | t | x | build-changing | open |"
for name, text in (
        ("one row", plain.replace(F2, f"{F2}\n<!-- {extra} -->")),
        ("one row, indented", plain.replace(F2, f"{F2}\n  <!-- {extra} -->  ")),
        ("two rows, over lines", plain.replace(F2, f"{F2}\n<!--\n{extra}\n{extra}\n-->")),
        ("two rows, the marks beside them", plain.replace(F2, f"{F2}\n<!-- {extra}\n{extra} -->")),
        ("two comments on one line", plain.replace(F2, f"{F2}\n<!-- {extra} --> <!-- {extra} -->")),
        ("a row that quotes the opening mark", plain.replace(F2, f"{F2}\n<!-- {extra.replace('| x |', '| `<!--` |')} -->")),
        ("a comment after a row's last pipe", plain.replace(F2, f"{F2} <!-- a note -->")),
        ("a comment with a pipe after a row's last pipe", plain.replace(F2, f"{F2} <!-- was minor|open --> <!-- b \\| c -->")),
        ("a comment before a row", plain.replace(F2, f"<!-- a note --> {F2}"))):
    same(f"mark c a real comment, {name}: not read, and the rows after it are", text)
old = Rec("wide").rounds(3, 3).text().replace("# Review record: x", "")
same("mark d a commented-out record above", "<!--\n" + old + "-->\n" + plain)
same("mark e a comment alone between the two tables", plain.replace("\n\n| id |", "\n<!-- the findings -->\n| id |"))
same("mark f a mark quoted in a line of prose", plain.replace("\n| review |", "\nThe seed quotes `<!--` here.\n\n| review |") + "\nand `-->` there\n")
same("mark g a header line that quotes the opening mark", plain.replace("docs/plans/x.md", "docs/plans/x.md, on `<!--`"))
same("mark i an indented comment above a header line", plain.replace("**Class:**", "  <!-- a --> <!-- b -->\n**Class:**").replace("**Decided:**", "\t<!-- c\nd -->  \n**Decided:**"))
rep = plain.replace(F2, "| id | round | by | topic | finding | class | status |\n" + F2)
rc, out, err, _ = run(rep)
ok("mark j a findings header repeated among the rows: refused, never a short count") if rep != plain and rc == 2 and not out and "not read" in err else bad("mark j", (rc, out, err))
same("mark k an opening mark that nothing closes", plain.replace("\n| review |", "\n<!-- a stray mark\n\n| review |"))

print(f"---- {PASS} passed, {FAIL} failed")
sys.exit(1 if FAIL else 0)
PY
