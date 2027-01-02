#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/event_checks.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""What each open ``event (<name>)`` gate's check says now (TD-219; ledgerboard's target design §4).

    event_checks.py [--ledger DIR] [--json] [--timeout S] [--host-config FILE]

An entry waiting on something outside the ledger carries ``**Blocked by:** event (<name>)`` and an
``**Event (<name>):**`` section whose ``check:`` line names one of ledgerboard's typed checks. For every
open entry's event gate this asks the forge the one fact its check needs and prints one line:

    TD-14 event (ac-vendors-v2-4): passed — ShiftLead/agent-cadence@<sha>

Each check has four outcomes (§4.2): **passed** (the gate may be lifted; the evidence is what a reviewer
re-runs: ``<repo>#<n>`` for ``pr-merged``, ``<repo>@<sha>`` for the others), **not yet**, **impossible**
(only a PR closed unmerged) and **error** (the check could not run: never read as not yet). By type:

- ``pr-merged <repo>#<n>``: merged is passed, closed unmerged impossible, open not yet; a PR the forge does
  not show is an error (a forge answers 404 for missing and for forbidden alike).
- ``file-contains <repo>[@<ref>] <path> "<text>"``: the file at the ref (default: the repo's default
  branch) holds the text, matched literally; a ref or file not there yet is not yet.
- ``ref-includes <repo>@<ref> <commit>``: the commit is the ref's or an ancestor of it; a ref or commit
  the forge does not know yet is not yet.

**The host's rules** (§4.4): a check reaches a repo only when it is on this machine's roster
(``$AGENT_CADENCE_REG_DIR`` honoured) *and* at least as visible as this ledger's own repo — a public
ledger's checks reach only public repos, since a public lift PR would leak one bit of a private one per
sweep. Anything either rule refuses, or a forge this cannot ask yet (github.com and GitLab are built, TD-228; a GitHub Enterprise host is not), is an
error. Each forge call is bounded by ``--timeout`` (default 30s), and a call past it is an error.

A ``host-log`` check (TD-230) is answered by this host's reader, ``hostlog.py check``, with the host file
``host-log.toml`` in the machine-scope directory; ``--host-config FILE`` names another (TD-239: a host that
keeps its file in its own store, as ShiftLead does). A host file that does not exist gives no outcome.

This is read-only: it lifts nothing and files nothing. It is the event runner the gate sweep feeds to
ledgerboard's ``sweep()`` (``results()`` gives the ``{(TD-n, name): (outcome, evidence)}`` it takes); the
sweep's own I/O, which writes the lifts and the board items, is ``gate_sweep.py``.

Exit 0 when every check ran (whatever it said), 1 when any is an error, 2 when the ledger cannot be read.
Stdlib only.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import forge as F  # sibling SYNC script: the one place a forge's CLI runs
import ledger as L  # sibling SYNC script: the ledger's readers and the roster resolver
import ledgerboard as LB  # sibling SYNC file: the ledger format, defined once

TIMEOUT = 30.0  # s per forge call: a check past it is an error (§4.2)
HOSTLOG_TIMEOUT = 120.0  # s per host-log check: the reader's own budget is at most 90 s (TD-045 rule 13)
HOSTLOG_FILE = "host-log.toml"  # the host's file for host-log checks, in the machine-scope directory (TD-230)
LOG_SOURCES = "docs/ledger/log-sources.toml"  # the repo's sources, read from the tree the ledger was read from
# How visible a repo is, least first: a check reaches a repo ranked at least as high as the ledger's own.
VISIBILITY = {"private": 0, "internal": 1, "public": 2}


def gates(text: str) -> list[dict]:
    """Every open entry's event gate, in ledger order: ``{id, name, check, problem, since}``, ``check`` the
    section's ``parse_check()`` reading (None when the section is missing or unreadable), ``problem``
    why the check cannot run as written (no section, two of one name, a bad ``check:`` line), else None,
    and ``since`` the gate's ``gate_added()`` date (a host-log check counts from the day after it)."""
    out = []
    for tid, body in LB._entry_texts(text).items():
        found = LB.entries(body)
        if not found or LB.first_word(found[0]["fields"].get("status")) in LB.ARCHIVED_WORDS:
            continue
        secs = LB.event_sections(body)
        for name in dict.fromkeys(LB.parse_gates(found[0]["blocked_raw"])["events"]):
            mine = [s for s in secs if s["name"] == name]
            added = LB.gate_added(body, f"event ({name})")
            rec = {"id": tid, "name": name, "check": None, "problem": None,
                   "since": added.isoformat() if added else None}
            if not mine:
                rec["problem"] = f"no **Event ({name}):** section"
            elif len(mine) > 1:
                rec["problem"] = f"{len(mine)} **Event ({name}):** sections"
            elif mine[0]["problem"]:
                rec["problem"] = mine[0]["problem"]
            else:
                rec["check"] = mine[0]["check"]
            out.append(rec)
    return out


def _passed(evidence: str) -> dict:
    return {"outcome": "passed", "evidence": evidence, "why": None}


def _not_passed(outcome: str, why: str) -> dict:
    return {"outcome": outcome, "evidence": None, "why": why}


def _pr_merged(c: dict, state: str | None) -> dict:
    """A pr-merged check's outcome, from the state the forge gives its pull request."""
    pr = f"{c['repo']}#{c['n']}"
    if state == "merged":
        return _passed(pr)
    if state == "closed":
        return _not_passed("impossible", f"{pr} closed unmerged")
    return _not_passed("not yet", f"{pr} is open")


def _lacks_text(c: dict, text: str | None, ref: str, sha: str) -> str | None:
    """Why a file-contains check has not passed, or None: `text` is the file at `ref`, None where there is none."""
    if text is not None and c["text"] in text:
        return None
    said = "has no such file" if text is None else "does not hold the text"
    return f"{c['path']} at {ref} ({sha[:12]}) {said}"


def _lacks_commit(c: dict, inc: bool | None, ref: str, sha: str) -> str | None:
    """Why a check for a commit has not passed, or None: `inc` is whether `ref` includes it, None where the forge lacks it."""
    if inc:
        return None
    said = "does not know the commit yet" if inc is None else f"{ref} ({sha[:12]}) does not include it"
    return f"{c['commit']}: {c['repo']} {said}"


class Runner:
    """Runs checks from one ledger's repo (``own``), through this machine's roster; each repo's forge
    and facts are read once a run."""

    def __init__(self, own: Path, roster: L.Roster | None = None, timeout: float = TIMEOUT,
                 log_sources: str | None = None, host_file: Path | None = None) -> None:
        self.own, self.roster, self.timeout = own, roster or L.Roster(), timeout
        # host-log (TD-230): the repo's log-sources.toml text, from the tree the ledger was read from (None:
        # read it from the working tree beside the ledger), and the host's file (default: host_file()).
        self.log_sources, self.host_file = log_sources, host_file
        self._own_vis: tuple[int | None, str] | None = None
        self._targets: dict[Path, tuple] = {}

    def _backend(self, root: Path) -> tuple[F.GitHub | F.GitLab, str]:
        """(backend, slug) of the repo at ``root``, from its origin; ForgeUnreadable when the forge has
        no backend, by its host or by the repo's `forge` setting, or is a host's this does not ask yet."""
        kind, slug = F.origin_forge(root)
        if kind == "gitlab" and slug:
            return F.GitLab(slug=slug, per_call=self.timeout), slug
        if slug and F.by_setting(slug):
            raise F.ForgeUnreadable(f"{root.name}: {F.forge_unread_line(slug)}")
        if kind != "github" or not slug:
            raise F.ForgeUnreadable(f"{root.name}: origin names no repo a forge can be asked about")
        if host := F.github_host(root):
            raise F.ForgeUnreadable(f"{root.name}: event checks read github.com repos only, not {host}")
        return F.GitHub(slug=slug, per_call=self.timeout), slug

    def own_visibility(self) -> tuple[int | None, str]:
        """(rank in VISIBILITY, why) of this ledger's own repo; None when it cannot be read."""
        if self._own_vis is None:
            try:
                be, slug = self._backend(self.own)
                self._own_vis = (VISIBILITY[be.repo_info(slug)["visibility"]], "")
            except F.ForgeUnreadable as e:
                self._own_vis = (None, f"this ledger's own repo: {e}")
        return self._own_vis

    def target(self, repo: str) -> tuple:
        """(backend, slug, info) of a check's ``<repo>``, or raises ForgeUnreadable naming the rule that
        refused it: not on the roster, or less visible than this ledger's own repo."""
        root, why = self.roster.root(repo)
        if root is None:
            raise F.ForgeUnreadable(f"{repo}: {why} (a check reaches only a roster repo)")
        if root not in self._targets:   # by clone, so `tgt` and `o/tgt` read its facts once
            try:
                be, slug = self._backend(root)
                info = be.repo_info(slug)
                mine, why = self.own_visibility()
                if mine is None:
                    raise F.ForgeUnreadable(why)
                if VISIBILITY[info["visibility"]] < mine:
                    raise F.ForgeUnreadable(f"{slug} is {info['visibility']}, less visible than this ledger's own "
                                            "repo — a check reaches only a repo at least as visible")
                self._targets[root] = (be, slug, info, None)
            except F.ForgeUnreadable as e:
                self._targets[root] = (None, None, None, str(e))
        be, slug, info, err = self._targets[root]
        if err is not None:
            raise F.ForgeUnreadable(err)
        return be, slug, info

    def host_log(self, gate: dict) -> dict:
        """A ``host-log`` gate's outcome from this host's reader, ``hostlog.py check`` (TD-230; ledgerboard
        TD-045 rule 13), run with the repo's log-sources.toml on stdin and the gate's ``since``. Its ``none``
        is ``outcome`` None: no outcome, so the gate is left out of the sweep's results. A non-zero exit,
        output that is not one JSON object, or no answer within HOSTLOG_TIMEOUT is error. With no host
        file the reader is not run: no outcome."""
        c = gate["check"]
        host = self.host_file or host_file()
        if not host.exists():
            return {"outcome": None, "evidence": None, "why": f"no host file ({host})"}
        url = (L._git(self.own, "remote", "get-url", "origin") or "").strip()
        repo = LB.origin_path(url)   # the ledger's <repo> id, as the sweep names it: host-less, on any forge
        if not repo:
            return {"outcome": "error", "evidence": None, "why": "this ledger's own repo has no <repo> id"}
        rank, _ = self.own_visibility()
        vis = next((name for name, r in VISIBILITY.items() if r == rank), "public")  # unknown reads as public (rule 11)
        line = " ".join(["host-log", c["source"]] + (["kind", c["kind"]] if c["kind"] else [])
                        + (["times", str(c["times"])] if c["times"] != 1 else []) + [f'"{c["text"]}"'])
        conf = self.log_sources
        if conf is None:
            p = self.own / LOG_SOURCES
            try:
                conf = p.read_text(encoding="utf-8") if p.is_file() else ""
            except (OSError, UnicodeDecodeError) as e:
                return {"outcome": "error", "evidence": None, "why": f"{LOG_SOURCES} cannot be read: {e}"}
        cmd = [sys.executable, str(Path(__file__).resolve().parent / "hostlog.py"), "check", "--repo-config", "-",
               "--host-config", str(host), "--repo", repo, "--visibility", vis]
        cmd += ["--since", gate["since"]] if gate.get("since") else []
        try:
            r = subprocess.run(cmd + [line], input=conf, capture_output=True, text=True, timeout=HOSTLOG_TIMEOUT,
                               check=False)
        except subprocess.TimeoutExpired:
            return {"outcome": "error", "evidence": None, "why": f"hostlog.py gave no answer in {HOSTLOG_TIMEOUT:g} s"}
        except OSError as e:
            return {"outcome": "error", "evidence": None, "why": f"hostlog.py could not run: {e}"}
        try:
            out = json.loads(r.stdout) if r.returncode == 0 else None
        except ValueError:
            out = None
        if not isinstance(out, dict) or out.get("outcome") not in LB.CHECK_OUTCOMES + ("none",):
            return {"outcome": "error", "evidence": None,
                    "why": f"hostlog.py gave no outcome (exit {r.returncode}): {r.stderr.strip()[:200]}"}
        if out["outcome"] == "none":
            return {"outcome": None, "evidence": None, "why": out.get("problem") or "this host declares no such source"}
        return {"outcome": out["outcome"], "evidence": out.get("evidence") if out["outcome"] == "passed" else None,
                "why": None if out["outcome"] == "passed" else (out.get("problem") or f"{out.get('count', 0)} counted")}

    def run(self, gate: dict) -> dict:
        """One gate's ``{outcome, evidence, why}``: evidence only on passed, why on every other outcome;
        ``outcome`` None is no outcome (a host-log check this host does not answer)."""
        c = gate["check"]
        if gate["problem"] or c is None:
            return _not_passed("error", gate["problem"] or "no check")
        if c["type"] == "host-log":   # it has no repo: never target(c["repo"])
            return self.host_log(gate)
        try:
            be, slug, info = self.target(c["repo"])
            if c["type"] == "pr-merged":
                return _pr_merged(c, be.pr_state_of(slug, c["n"]))
            ref = c["ref"] or info["default_branch"]
            sha = be.ref_sha(slug, ref)
            if sha is None:
                return _not_passed("not yet", f"{c['repo']} has no {ref} yet")
            if c["type"] == "file-contains":
                why = _lacks_text(c, be.file_at(slug, c["path"], sha), ref, sha)
            else:
                why = _lacks_commit(c, be.includes(slug, sha, c["commit"]), ref, sha)
        except F.ForgeUnreadable as e:
            return _not_passed("error", str(e))
        return _not_passed("not yet", why) if why else _passed(f"{c['repo']}@{sha}")


def host_file() -> Path:
    """This machine's host file for host-log checks: ``host-log.toml`` in the machine-scope directory
    (``$AGENT_CADENCE_REG_DIR``, else ``${XDG_CONFIG_HOME:-~/.config}/agent-cadence``, cadence.md §9)."""
    import cadence_config as C  # sibling SYNC script: the machine-scope directory, resolved once (beside cadence.toml)
    return Path(C.machine_path()).parent / HOSTLOG_FILE


def results(text: str, runner: Runner) -> dict:
    """``{(TD-n, event name): (outcome, evidence)}`` for every open event gate of ``text`` that has an
    outcome, as ledgerboard's ``sweep()`` takes its ``results``: a gate with none is left out."""
    return {(g["id"], g["name"]): (r["outcome"], r["evidence"]) for g in gates(text) for r in [runner.run(g)]
            if r["outcome"] is not None}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--ledger", help="a v1 file or a v2 directory; default: this work tree's docs/ledger/, "
                                     "else docs/technical_debt.md")
    ap.add_argument("--timeout", type=float, default=TIMEOUT, help=f"seconds per forge call (default {TIMEOUT:g})")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--host-config", metavar="FILE",
                    help=f"the host file for host-log checks (default: {HOSTLOG_FILE} in the machine-scope "
                         "directory); one that does not exist gives those checks no outcome")
    a = ap.parse_args(argv)
    top = L._toplevel()
    io = L.fs_io()
    ledger = Path(a.ledger) if a.ledger else top / L.ledger_at(top, (lambda p: io[0](str(top / p)), io[1]))
    text, _ = L.read_pair(str(ledger), None, io)
    if text is None:
        print(f"event_checks: cannot read {ledger}", file=sys.stderr)
        return 2
    runner = Runner(top, timeout=a.timeout,
                    host_file=Path(os.path.expanduser(a.host_config)) if a.host_config else None)
    rows = [{**g, **runner.run(g)} for g in gates(text)]
    if a.json:
        print(json.dumps({"checks": [{k: r[k] for k in ("id", "name", "check", "outcome", "evidence", "why")}
                                     for r in rows]}, indent=2, ensure_ascii=False))
    elif not rows:
        print(f"no open event gates in {ledger}")
    for r in rows if not a.json else []:
        print(f"{r['id']} event ({r['name']}): {r['outcome'] or 'no outcome'} — {r['evidence'] or r['why']}")
    return 1 if any(r["outcome"] == "error" for r in rows) else 0


if __name__ == "__main__":
    sys.exit(main())
