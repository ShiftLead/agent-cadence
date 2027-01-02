#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/forge.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""The forge adapter (TD-103, the decision in TD-097): every question the PR tooling asks a
forge goes through here, in one neutral shape, so a second forge is one more backend and
never a branch in each caller.

Callers: check_cadence.py (the rows), nudge_user_attention.py (the open-PR line, the settings
line, the remote tier), adopt_repo_settings.sh (through the CLI below), the
stranded-work sweep (`nothing-left`), hydrate_worktree.sh (`merged-pr`), a session picking a TD (`in-flight`, cadence.md §2.9). No
other script runs the forge's CLI (`gh`, `glab`): a new question is an operation here first.

Which forge (cadence.md §9.18, the `forge` key): `auto` (the default) reads origin's host —
github.com is GitHub, gitlab.com or a host whose first label is `gitlab` is GitLab (TD-104),
anything else is a forge the cadence cannot read yet, never GitHub by default; `github` says
a host under another name (GitHub Enterprise) is GitHub, `gitlab` the same for GitLab;
`bitbucket` and `gitea` (Forgejo's value too) name a forge that has no backend here yet, whatever
origin's host is (TD-430): every caller says so, and asks no forge about this repo;
`none` says there is no PR API at all (TD-105): check_cadence.py --since reads the review
line from each commit's body (NoForge), and every other caller says "no forge" once. An origin that names no host (a local path, file://) is read with the
GitHub backend, as before TD-103: `gh` then answers or fails on its own.

Every operation raises ForgeUnreadable(reason) when it cannot ask — no CLI, not
authenticated, offline, an unsupported forge — and a caller turns that into "cannot see",
never into an empty answer (cadence.md §7). The backend shells out to the forge's own CLI
and never holds a credential: `gh` for GitHub, `glab` for GitLab (whose facts were read
from a real project with glab 1.123.0 — docs/plans/2026-10-12-forge-adapter.md, *GitLab, as
read*).

    forge.py check                     exit 0 when the forge here can be read (its CLI present
                                       and authenticated), else the reason, exit 2
    forge.py has-cli [SLUG]            exit 0 when the forge's CLI is installed, else the reason, exit 2
    forge.py origin-slug               the SLUG of the repo in the current directory, from origin; exit 2 with the
                                       reason when there is none, 3 when the reason is the `forge` setting's value
                                       (a forge with no backend, or no value it knows)
    forge.py wanted SLUG [--no-auto-delete]
                                       one "name=value" line per merge setting the cadence wants
    forge.py repo-settings SLUG        the same lines with the repo's values (null: unreadable)
    forge.py patch-settings SLUG name=value…
                                       write those settings
    forge.py auto-rebase SLUG          one line in the form `scanning` has, for GitLab's *Enable automatic rebase prior
                                       to merge* (cadence.md §4.7, TD-469); nothing on GitHub, which has no such setting
    forge.py set-auto-rebase SLUG      turn it on, only where it reads as drift and merge_method is ff: a line, `applied`,
                                       `refused` with the forge's words, or `skipped` with why; exit 1 on the last two
    forge.py scanning [SLUG]           one line per setting of the forge's own scanning (cadence.md §4.7,
                                       TD-372), tab-separated: its name, its state (ok, drift, n/a,
                                       not-checked, unreadable), what was read, and for a drift only
                                       the repo's own file can cure, that cure (its newlines as \\n).
                                       Exit 0 whatever the states. On a host no backend reads it asks
                                       nothing, prints where to look there, and exits 2; the advice to set
                                       `forge` is left out for this checkout's own host where it is set
                                       to bitbucket or gitea
    forge.py set-scanning SLUG name…   turn those on, each only where it reads as drift; for each not on already,
                                       a line, `applied` or `refused` with the forge's words; exit 1 on a refusal
    forge.py required-precheck [SLUG]  one line in the same form: whether the forge refuses a merge into the
                                       default branch whose head has no passing cadence/precheck, with
                                       nobody let past (cadence.md §4.7, TD-427). With no SLUG, the repo of the
                                       current directory; one given by name is not-checked, since whether a
                                       repo sets `precheck` is read from its checkout. --refuses prints
                                       instead what the forge will refuse once require-precheck has run
    forge.py require-precheck          have the forge refuse it, for the repo of the current directory, only
                                       where that reads as drift; `applied` or `refused` as above. On GitHub
                                       a new ruleset of its own, the others left as they are; on GitLab two settings
    forge.py nothing-left N            exit 0 when PR N has nothing left to merge (every file it
                                       changes is already the same on origin/<base>: its changes
                                       landed by another PR — TD-114), 1 when it has or is not
                                       open (merged, closed), 2 when git
                                       here cannot tell (its head not fetched, no origin/<base>)

    forge.py merged-pr SHA --into BRANCH [--within S]
                                       exit 0 when a PR merged into BRANCH held commit SHA — its head, or
                                       an ancestor of its head — and which PR (TD-424): the work landed,
                                       whatever became of the files since. 1 when none did, saying what
                                       was found instead (an open PR, one closed, one merged elsewhere);
                                       2 when the forge could not be asked, or not within S seconds.
                                       The commit is asked about, never a branch's name

    forge.py squash-message N --gate FILE --out DIR [--unverified WHY]
                                       compose PR N's squash message (TD-177's design 2, TD-232):
                                       DIR/subject, DIR/body (its last paragraph the trailers:
                                       Co-Authored-By, Agent-Model, the gate file's Review: and
                                       Precheck:, Merge-override: with --unverified, Merged-by:)
                                       and DIR/sha (the gate's head). Merges nothing; exit 2 and
                                       nothing written when it refuses: no gate file, another
                                       PR's, no head, an unverified one without --unverified (or
                                       --unverified on one that passed), a bad AGENT_NAME or no
                                       name at all, commits it cannot read whole

    forge.py in-flight TD-NNN          is the entry already being worked (cadence.md §2.9): the PRs
                                       naming it in any state, origin's branches naming it, and its
                                       Status on origin/<default> (fetched); exit 1 when an open or
                                       merged PR (not the one that filed it) or a branch names it,
                                       or it is archived; 0 when nothing does; 2 when a lookup
                                       could not be made or the id is in neither file

SLUG is `owner/repo` (github.com) or `host/owner/repo` (`host/group/sub/repo` on GitLab), and
picks the forge itself; the other commands read the forge of the repo in the current
directory. A value with a newline or a quote in it (GitLab's squash template) is printed as
a JSON string, on both sides of the comparison, and patch-settings reads it back.

Stdlib only.
"""

from __future__ import annotations

import argparse
import ipaddress
import json
import os
import re
import subprocess
import sys
import time
from collections.abc import Callable, Mapping
from datetime import datetime, timezone
from functools import partial
from pathlib import Path
from types import MappingProxyType
from typing import Any, NamedTuple
from urllib.parse import quote, urlencode

# The forges the setting may name that no backend reads yet (TD-430), as a line for a person writes them
UNBUILT = MappingProxyType({"bitbucket": "Bitbucket", "gitea": "Gitea"})
KNOWN = ("auto", "github", "gitlab", *UNBUILT, "none")
NOT_FOUND = -4   # a remote-tier probe's rc for "the forge says there is no such file"
# How GitHub Actions begins the annotation on a job it refused to start (billing, spending limit) — TD-115
_NOT_STARTED = "The job was not started because"


def fit(text: str, limit: int) -> str:
    """``text`` within ``limit`` characters, a cut one ending in ``…`` (TD-227), never sliced bare."""
    return text if len(text) <= limit else text[:max(limit - 1, 0)].rstrip() + "…"


class ForgeUnreadable(Exception):
    pass


PRECHECK = "cadence/precheck"   # the commit status precheck.py records; parity (cadence.md §7.9): check_cadence.py's PRECHECK
AUTO_REBASE = "automatic_rebase_enabled"   # GitLab's *Enable automatic rebase prior to merge*, as its API names it (TD-469)
GATE = "required_precheck"      # the settings row that says whether the forge asks for it (TD-427)


class Scan(NamedTuple):
    """One setting of a forge, judged: its own scanning (cadence.md §4.7, TD-372), the merge gate (TD-427), or GitLab's
    automatic rebase (TD-469). A drift with a `cure` is
    one no API call can write: a line in the repo's own file."""
    name: str
    state: str   # ok | drift | n/a | not-checked | unreadable
    read: str    # what was read, or why it could not be
    cure: str = ""


class ChecksForbidden(ForgeUnreadable):
    """GitHub answered 403 on a commit's check runs while its commit statuses read (TD-156):
    a fine-grained token can hold Commit statuses but no Checks permission exists for one.
    `statuses` holds what was read. A caller that does not know this case reads it as any
    ForgeUnreadable — no evidence — so only the ci row decides what the statuses may prove."""

    def __init__(self, reason: str, statuses: list[dict]):
        super().__init__(reason)
        self.statuses = statuses


def setting(root: "Path | str | None") -> str:
    """The `forge` key for the repo at root (default "auto"). An unreadable settings file
    still lets CADENCE_FORGE count, then falls back to auto — the classifier below is
    loud about any host it does not know, so auto never reads a stranger as GitHub."""
    try:
        here = str(Path(__file__).resolve().parent)
        if here not in sys.path:
            sys.path.insert(0, here)
        import cadence_config as C
        top = C.repo_root(str(root or "."))
        raw, _ = C.resolve("forge", C.sources(top))
    except Exception:  # noqa: BLE001 — no helper, or an unreadable file
        raw = os.environ.get("CADENCE_FORGE", "").strip() or "auto"
    return str(raw).strip().lower() or "auto"


def _origin_url(root: "Path | str") -> str:
    """Origin's URL as git gives it; "" when there is none, or git cannot say."""
    try:
        r = subprocess.run(["git", "-C", str(root), "remote", "get-url", "origin"],
                           check=False, capture_output=True, text=True, errors="surrogateescape", timeout=10)  # it can be a path, which need not be UTF-8 (TD-551)
    except (OSError, subprocess.SubprocessError):
        return ""
    return r.stdout.strip() if r.returncode == 0 else ""


def _origin(root: Path) -> tuple[str | None, str]:
    """(host, path) of origin's URL; host None when origin names none (no origin, a local
    path, file://)."""
    raw = _origin_url(root)
    # The host is read from the URL's own shape, not through a normalizer, so any scheme
    # (ssh://, git://, HTTPS://) and any user (deploy@host:a/b) names its forge.
    m = re.fullmatch(r"([A-Za-z][A-Za-z0-9+.-]*)://(?:[^@/]*@)?([^/:]*)(?::\d*)?(/.*)?", raw)
    if m:
        if m.group(1).lower() == "file":
            return None, ""
        host, path = m.group(2).lower(), m.group(3) or ""
    else:
        # scp-like user@host:path; a bare owner/repo (a legacy *lock* form) or a local path
        # has no host — it would read as github.com through the lock normalizer, so never here
        m = re.fullmatch(r"[^/@:]+@([^/:]+):(.*)", raw)
        if not m:
            return None, ""
        host, path = m.group(1).lower(), m.group(2)
    return (host or None), path


def _slug(path: str, deep: bool = False) -> str | None:
    """owner/repo from origin's path; deep allows GitLab's group/sub/repo."""
    slug = re.sub(r"\.git$", "", path.strip("/")).lower()
    return slug if re.fullmatch(r"[^/]+(/[^/]+)+" if deep else r"[^/]+/[^/]+", slug) else None


def is_gitlab_host(host: str) -> bool:
    """`auto`'s GitLab: gitlab.com, or a host whose first label is gitlab (gitlab.corp.example)."""
    return host == "gitlab.com" or host.split(".", 1)[0] == "gitlab"


def origin_forge(root: Path) -> tuple[str, str | None]:
    """Classify a repo's origin once (TD-098, moved here by TD-103): ("github", "owner/repo")
    for GitHub; ("gitlab", "host/group/repo") for GitLab (TD-104; None in place of the slug
    when origin names no project to ask about); ("other", host) for a forge the cadence
    cannot read yet (Gitea, a GitHub Enterprise host not named by `forge = "github"`);
    ("other", "=gitea") for a setting that names such a forge, whatever origin is (TD-430), and
    ("other", "!typo") for one that is no value it knows: neither is a host (by_setting() tells);
    ("other", "none") for `forge = "none"` (TD-105); ("none", None) for no origin, or one that
    names no host (a local path, a bare file:// clone: what every test fixture uses) — there
    the caller behaves as before. A detector told "other" says it could not look, never stays
    quiet: an empty answer must mean nothing there (cadence.md §7)."""
    want = setting(root)
    host, path = _origin(Path(root))
    if want == "none":
        return "other", "none"
    if want not in KNOWN:
        return "other", f"!{want}"
    if want in UNBUILT:
        return "other", f"={want}"
    if want == "gitlab" or (want == "auto" and host and is_gitlab_host(host)):
        slug = _slug(path, deep=True) if host else None
        return "gitlab", f"{host}/{slug}" if slug else None
    if not host:
        return ("github", None) if want == "github" else ("none", None)
    if host == "github.com" or want == "github":
        slug = _slug(path)
        if host == "github.com":
            return ("github", slug) if slug else ("none", None)
        return "github", slug
    return "other", host


def _gh_host(root: "Path | str") -> tuple[str | None, bool]:
    """(github_host()'s answer, whether ssh reaches that host at a bare address). `gh` puts the address in origin's
    place before it compares origin with GH_HOST, so there it finds no remote of the host and must be told the
    repo (TD-445)."""
    host, _ = _origin(Path(root))
    if host is None or host == "github.com":
        return None, False
    # the alias in the case origin writes it, which ssh's `Host` lines match by
    m = re.match(r"(?:(?:git\+)?ssh://(?:[^@/]*@)?|[^/@:]+@)([^/:]+)", _origin_url(root), re.IGNORECASE)
    try:
        said = subprocess.run(["ssh", "-G", "--", m.group(1)], check=False, capture_output=True,
                              text=True, timeout=10).stdout if m else ""
    except (OSError, subprocess.SubprocessError):
        said = ""   # no ssh to ask: the host as origin writes it
    real = next((ln.split(None, 1)[1].strip().lower() for ln in said.splitlines()
                 if ln.lower().startswith("hostname ")), host)
    by_address = False
    try:   # an address is only where ssh reaches the host, which keeps its name
        ipaddress.ip_address(real)
        real, by_address = host, real != host
    except ValueError:
        pass
    return (None, False) if real in ("github.com", "ssh.github.com") else (real, by_address)


def github_host(root: "Path | str") -> str | None:
    """The host `gh` is to ask for a repo that is read as GitHub (TD-403): origin's own, or None for github.com
    and for an origin that names no host, where `gh` picks as it always has. An ssh origin may name an alias of
    the person's ssh config (`git@github-work:o/r`), so ssh says what it stands for, as gh asks it."""
    return _gh_host(root)[0]


def by_setting(host: str) -> bool:
    """Whether what origin_forge() gave beside "other" is the `forge` setting's own value, one with no backend or
    one it does not know, and so no host."""
    return host.startswith(("=", "!"))


def forge_unread_line(host: str) -> str:
    """The one wording every detector uses for an origin it cannot read (TD-098), or a setting that names a forge
    it cannot (TD-430)."""
    if host.startswith("="):
        return (f"PRs not checked: the forge setting (docs/cadence.toml or CADENCE_FORGE) says {UNBUILT[host[1:]]}, "
                "which the cadence cannot read yet (TD-097)")
    if host.startswith("!"):
        return (f"PRs not checked: the forge setting {host[1:]!r} is not one of "
                f"{', '.join(KNOWN)} (docs/cadence.toml or CADENCE_FORGE)")
    if host == "none":
        return ('no forge (forge = "none" in docs/cadence.toml): PR checks read the commit log only '
                "— check_cadence.py --since reads each commit's cadence-review: line (TD-105)")
    return f"PRs not checked: origin is {host}, which the cadence cannot read yet (TD-097)"


GITLAB_NO_PROJECT = ('PRs not checked: the forge is GitLab, but origin names no project to ask '
                     "about (forge = \"gitlab\" needs an origin like gitlab.example/group/repo)")


def backend(root: "Path | str | None" = None, **kw: "Path | str | dict | float | None") -> "GitHub | GitLab":
    """The backend for the repo at root (default: the current directory's). Raises
    ForgeUnreadable with the "PRs not checked" line for a forge with no backend."""
    kind, host = origin_forge(Path(root or "."))
    if kind == "other":
        raise ForgeUnreadable(forge_unread_line(host or "?"))
    if kind == "gitlab":
        if not host:
            raise ForgeUnreadable(GITLAB_NO_PROJECT)
        return GitLab(slug=host, **kw)
    at, by_address = _gh_host(root or ".")
    return GitHub(slug=host, host=at, by_address=by_address, **kw)


class NoForge:
    """`forge = "none"` (TD-105): a repo with no PR API, such as a bare repo over ssh. There
    are no PRs, so the §4.9 review line goes in the squash commit's body, and
    check_cadence.py --since reads every commit on the default branch from git (its direct
    audit). Only what that needs is here: a PR question raises ForgeUnreadable with the
    "no forge" line, and the other callers never get this backend (backend() raises the same
    line for them)."""

    name = "none"
    cli = "git"
    subject_re = re.compile(r"(?!)")   # no PR marks a subject: every commit is read

    @staticmethod
    def missing() -> None:
        return None

    @staticmethod
    def merged_since(when: str, limit: int) -> list[dict]:
        return []

    @staticmethod
    def pr(n: int) -> dict:
        raise ForgeUnreadable(forge_unread_line("none"))

    @staticmethod
    def prs_for_branch(branch: str, limit: int = 5) -> list[dict]:
        raise ForgeUnreadable(forge_unread_line("none"))

    @staticmethod
    def prs_naming(text: str, limit: int = 50) -> list[dict]:
        raise ForgeUnreadable(forge_unread_line("none"))


# --- GitHub -----------------------------------------------------------------------------


# The fields check_cadence.py's rows read, in gh's names (the neutral record below maps them);
# createdAt is a lift PR's lower bound, which ledgerboard's lift_pr_verdict() checks (TD-218);
# commits is how many the PR carried, which a tool carve-out reads for a merged PR (TD-224);
# changedFiles is how many files it changes, which tells a cut `files` from a whole one (TD-456).
PR_FIELDS = (
    "number,url,state,title,body,baseRefName,headRefName,headRefOid,mergedAt,mergeCommit,files,changedFiles,updatedAt,"
    "isCrossRepository,createdAt,commits"
)
# What every gh-driven caller's env adds: a call from a hook or a sweep must never prompt.
_QUIET = {"GH_PROMPT_DISABLED": "1"}


class _CLI:
    """What every backend shares: the one place its CLI runs, under the remote tier's budget,
    and the errors turned into ForgeUnreadable."""

    cli = ""
    name = ""

    def __init__(self, slug: str | None = None, cwd: "Path | str | None" = None,
                 spent: dict | None = None, per_call: float = 60.0, total: float | None = None):
        self.slug, self.cwd = slug, cwd
        # The remote tier's budget (nudge_user_attention.py): elapsed time is booked into
        # spent["t"]; a call past `total` is not made, and spent["hit"] says so.
        self.spent, self.per_call, self.total = spent, per_call, total

    # -- the one place the CLI runs --------------------------------------------------------

    def call(self, args: list[str], timeout: float | None = None,
             env: dict | None = None, stdin: str | None = None) -> tuple[int, str, str]:
        """(rc, stdout, stderr) of one CLI call, ``stdin`` its input; rc -1 timeout, -2 budget exhausted (not
        attempted), -3 the CLI not installed."""
        cap = timeout if timeout is not None else self.per_call
        if self.spent is not None and self.total is not None:
            remaining = self.total - self.spent["t"]
            if remaining <= 0:
                self.spent["hit"] = True
                return -2, "", "remote-tier budget exhausted"
            cap = min(cap, remaining)   # the budget may truncate below the per-call cap
        t0 = time.monotonic()
        try:
            r = subprocess.run([self.cli, *args], cwd=self.cwd, check=False, capture_output=True,
                               text=True, timeout=cap, input=stdin,
                               env=None if env is None else {**os.environ, **env})
            return r.returncode, r.stdout, r.stderr
        except FileNotFoundError:
            return -3, "", f"{self.cli} not installed"
        except subprocess.TimeoutExpired:
            return -1, "", f"timeout after {cap:g}s" if self.spent is not None else f"{self.cli} timed out"
        finally:
            if self.spent is not None:
                self.spent["t"] += time.monotonic() - t0

    def _run(self, args: list[str], timeout: float | None = None, env: dict | None = None) -> str:
        rc, out, err = self.call(args, timeout, env)
        if rc == 0:
            return out
        if rc == -3:
            raise ForgeUnreadable(err)
        msg = (err or out).strip()
        raise ForgeUnreadable(msg.splitlines()[-1] if msg else f"{self.cli} failed")

    def _json(self, args: list[str]) -> Any:   # the forge's JSON: what was asked decides its shape
        try:
            return json.loads(self._run(args))
        except ValueError as e:
            raise ForgeUnreadable(f"{self.cli} gave unparseable JSON ({e})") from None

    def _lines(self, args: list[str]) -> list[dict]:
        try:
            return [json.loads(ln) for ln in self._run(args).splitlines() if ln.strip()]
        except ValueError as e:
            raise ForgeUnreadable(f"{self.cli} gave unparseable JSON ({e})") from None

    def auth_scope(self) -> list[str]:
        return []

    def required_checks(self, branch: str) -> list[str] | None:
        """The check names the forge requires on `branch` before a merge (TD-178); None when
        this forge has no such read (GitLab), so the ci row judges every run as before."""
        return None

    # -- a branch that is behind (cadence.md §4.7, TD-469): GitLab's alone ------------------------

    @staticmethod
    def merge_scans(repo: dict) -> list[Scan]:  # noqa: ARG004 — GitLab's says what of it reads
        """The merge settings the repo's own JSON may lack, judged with no further call."""
        return []

    def auto_rebase(self, slug: str) -> list[Scan]:  # noqa: ARG002 — as merge_scans
        return []

    def set_auto_rebase(self, slug: str) -> tuple[str, str]:  # noqa: ARG002 — as merge_scans
        """(`applied`, `skipped` or `refused`, why); ("", "") where it is on already."""
        return "skipped", f"{self.name or 'this forge'} has no such setting"

    # -- the forge's own scanning (cadence.md §4.7, TD-372) ------------------------------------

    def _said(self, rc: int, out: str, err: str) -> str:
        """The forge's own words for a call that failed, on one line."""
        return " ".join((err or out).split()) or f"{self.cli} failed ({rc})"

    @staticmethod
    def secret_scans(repo: dict) -> list[Scan]:  # noqa: ARG004 — GitHub's says what of it reads
        """The secret settings the repo's own JSON holds, judged with no further call: GitHub's alone."""
        return []

    def scanning(self, slug: str) -> list[Scan]:
        raise ForgeUnreadable(f"scanning on {self.name or 'this forge'} is not built")

    def _write_scans(self, slug: str, names: list[str]) -> dict[str, str | None]:
        """Turn ``names`` on; each one's refusal in the forge's words, or None."""
        raise ForgeUnreadable(f"scanning on {self.name or 'this forge'} is not built")

    def set_scanning(self, slug: str, names: list[str]) -> list[tuple[str, str | None]]:
        """Turn on each of ``names`` that reads as drift now, so that no caller can send what is paid or
        what refuses nothing. (name, why it was refused, or None) for each not already on."""
        rows = {r.name: r for r in self.scanning(slug)}
        why = {n: f"not a scanning setting of {self.name}" if n not in rows
               else f"reads {rows[n].state}, so it is not written: {rows[n].read}"
               for n in names if n not in rows or rows[n].state not in ("ok", "drift") or rows[n].cure}
        write = [n for n in rows if n in names and n not in why and rows[n].state == "drift"]
        done: dict[str, str | None] = self._write_scans(slug, write) if write else {}
        return [*done.items(), *why.items()]

    # -- the forge holding the merge gate (cadence.md §4.7, TD-427) -----------------------------

    gate_refuses = ""   # what the forge will refuse once _write_gate has written, said before it is asked for

    def _gate(self, slug: str) -> Scan:
        """Whether the forge refuses a merge with no passing precheck, on a repo that sets one."""
        raise ForgeUnreadable(f"{GATE} on {self.name or 'this forge'} is not built")

    def _write_gate(self, slug: str) -> str | None:
        """Have the forge refuse it; its refusal in its own words, or None."""
        raise ForgeUnreadable(f"{GATE} on {self.name or 'this forge'} is not built")

    def gate(self, slug: str, sets_precheck: bool | None) -> Scan:
        """The one row; ``sets_precheck`` None for a repo whose settings file is not the one here."""
        if sets_precheck is None:
            return Scan(GATE, "not-checked", "whether a repo given by name sets a precheck is not read: run this in its checkout")
        if not sets_precheck:
            return Scan(GATE, "n/a", "docs/cadence.toml sets no precheck")
        try:
            return self._gate(slug)
        except ForgeUnreadable as e:
            return Scan(GATE, "unreadable", str(e))

    def set_gate(self, slug: str, sets_precheck: bool | None) -> str | None:
        """Write it only where it reads as drift now; why it was refused, or None."""
        row = self.gate(slug, sets_precheck)
        if row.state == "ok":
            return None
        if row.state != "drift":
            return f"reads {row.state}, so it is not written: {row.read}"
        return self._write_gate(slug)

    # -- event checks (TD-219; ledgerboard's target design §4.2) -----------------------------
    # A backend that has not built them says so, and the check reads as an error, never as
    # "not yet" (§4.2: a check that could not run is broken).

    def _no_events(self) -> str:
        return f"event checks on {self.name or 'this forge'} are not built yet (TD-219)"

    def repo_info(self, slug: str) -> dict:
        raise ForgeUnreadable(self._no_events())

    def pr_state_of(self, slug: str, n: int) -> str:
        raise ForgeUnreadable(self._no_events())

    def ref_sha(self, slug: str, ref: str) -> str | None:
        raise ForgeUnreadable(self._no_events())

    def file_at(self, slug: str, path: str, sha: str) -> str | None:
        raise ForgeUnreadable(self._no_events())

    def includes(self, slug: str, sha: str, commit: str) -> bool | None:
        raise ForgeUnreadable(self._no_events())

    def prs_with_commit(self, sha: str) -> list[dict] | None:
        raise ForgeUnreadable(f"a commit's PRs on {self.name or 'this forge'} are not built yet (TD-424)")

    # -- the gate sweep's PRs (TD-219): this repo's own, from its checkout --------------------

    def open_prs_files(self, limit: int = 100) -> list[dict]:
        raise ForgeUnreadable(self._no_events())

    def pr_diff(self, n: int) -> str:
        raise ForgeUnreadable(self._no_events())

    def create_pr(self, head: str, base: str, title: str, body: str) -> str:
        raise ForgeUnreadable(self._no_events())

    def missing(self) -> str | None:
        """Why the CLI cannot be run at all, or None."""
        from shutil import which
        return None if which(self.cli) else f"{self.cli} is not installed"

    def check(self) -> str | None:
        """Why this forge cannot be asked at all (no CLI, not authenticated), or None."""
        gone = self.missing()
        if gone:
            return gone
        scope = self.auth_scope()
        rc, _, _ = self.call(["auth", "status", *scope], timeout=30)
        return None if rc == 0 else f"{self.cli} is not authenticated ({' '.join([self.cli, 'auth', 'login', *scope])})"


class GitHub(_CLI):
    """Today's `gh` calls, moved (TD-103) — the argv of each is what the caller ran before,
    so the suites' `gh` shims answer them unchanged."""
    STATUS_LIMIT = 140   # a commit status's description

    name = "github"
    cli = "gh"
    # A squash's subject ends "(#N)"; a merge commit's starts "Merge pull request #N".
    # The §4.6 audit's fallback when the merged list is unreadable; the list is the source.
    subject_re = re.compile(r"\(#\d+\)$|^Merge pull request #\d+ ")
    # cadence.md §4's merge settings, in the API's names: the settings line and
    # adopt_repo_settings.sh both read this one copy.
    settings_wanted = {"allow_squash_merge": True, "allow_merge_commit": False,
                       "allow_rebase_merge": False, "delete_branch_on_merge": True}
    auto_delete = "delete_branch_on_merge"
    SECRETS = ("secret_scanning", "secret_scanning_push_protection")

    def __init__(self, slug: str | None = None, host: str | None = None, by_address: bool = False, **kw):  # noqa: ANN003 — _CLI's own
        super().__init__(slug=slug, **kw)
        self.host = host   # a GitHub under a name of its own; None: the one `gh` picks
        # The repo `gh` is told, where it cannot find it from the remotes (_gh_host). Elsewhere it is not told: in a
        # fork's checkout `gh` picks the remote whose pull requests are meant, and that need not be origin.
        self.repo = f"{host}/{slug}" if by_address and host and slug else None

    def call(self, args: list[str], timeout: float | None = None,
             env: dict | None = None, stdin: str | None = None) -> tuple[int, str, str]:
        if self.host:
            env = {**(env or {}), "GH_HOST": self.host, **({"GH_REPO": self.repo} if self.repo else {})}
        return super().call(args, timeout, env, stdin)

    @staticmethod
    def ref(n: int | None) -> str:
        return f"#{n}"

    def auth_scope(self) -> list[str]:
        return ["--hostname", self.host] if self.host else []

    def retarget_hint(self, n: int, base: str) -> str:
        # Not `gh pr edit --base` (TD-143): on gh 2.46 it fails on the retired Projects
        # (classic) GraphQL field and leaves the base as it was. gh fills {owner}/{repo},
        # and asks github.com unless told the host.
        at = f"--hostname {self.host} " if self.host else ""
        repo = self.slug if self.repo else "{owner}/{repo}"
        return f"`gh api {at}-X PATCH repos/{repo}/pulls/{n} -f base={base}`, before deleting the old base"

    def landed_pr_hint(self, branch: str) -> str:
        at = f"--repo {self.repo} " if self.repo else ""
        return f"gh pr list {at}--head {branch} --state merged"

    # -- PRs ---------------------------------------------------------------------------------

    @classmethod
    def record(cls, p: dict) -> dict:
        """gh's PR JSON as the neutral record (only the fields gh was asked for are filled)."""
        n = p.get("number")
        return {
            "number": n,
            "ref": cls.ref(n),
            "url": p.get("url"),
            "state": str(p.get("state") or "").lower(),   # open | merged | closed
            "title": p.get("title"),
            "body": p.get("body"),
            "base": p.get("baseRefName"),
            "head": p.get("headRefName"),
            "head_sha": p.get("headRefOid"),
            "cross_repo": p.get("isCrossRepository"),   # a fork's head (TD-186); None when not asked
            "merged_at": p.get("mergedAt"),
            "merge_sha": (p.get("mergeCommit") or {}).get("oid"),
            "files": [f.get("path") for f in p.get("files") or []],
            "updated_at": p.get("updatedAt"),
            "created_at": p.get("createdAt"),
            # how many commits the PR carried (TD-224); None when gh was not asked for them
            "commits": len(p["commits"]) if isinstance(p.get("commits"), list) else None,
        }

    GH_FILES = 100   # where gh's own `files` list stops, saying nothing (gh 2.46)

    def _files(self, p: dict) -> tuple[list[str | None], str | None]:
        """(the paths a PR changes, why they are not all of them or None), from gh's JSON of it with ``files``
        and ``changedFiles`` (TD-456). gh's list stops at 100, so one shorter than the PR's own count is read
        again from the REST list, whose pages hold up to 3,000 by GitHub's documentation. Never raises: a
        caller that reads no file goes on, and one that does looks at ``files_cut``."""
        paths = [f.get("path") for f in p.get("files") or []]
        n, count = p.get("number"), p.get("changedFiles")
        if len(paths) == count or (count is None and len(paths) < self.GH_FILES):
            return paths, None
        try:
            whole = [f["filename"] for f in _pages(self._run(
                ["api", "--paginate", f"repos/{{owner}}/{{repo}}/pulls/{n}/files?per_page=100"]))]
        except (ForgeUnreadable, ValueError, KeyError, TypeError) as e:   # but the first: an answer that is no list of files
            return paths, f"{self.ref(n)}'s changed files could not all be read ({len(paths)} of {count}): {e}"
        if len(whole) != count:
            return whole, f"{self.ref(n)}'s changed files could not all be read: GitHub lists {len(whole)} and counts {count}"
        return whole, None

    def pr(self, n: int | str) -> dict:
        """The PR's record; ``files_cut`` says why its ``files`` are not all it changes, None when they are."""
        p = self._json(["pr", "view", str(n), "--json", PR_FIELDS])
        rec = self.record(p)
        rec["files"], rec["files_cut"] = self._files(p)
        return rec

    @staticmethod
    def pr_commits(pr: dict) -> int | None:
        """How many commits the PR carried, from its record (pr() asks gh for them); None when unknown."""
        return pr.get("commits")

    def prs_for_branch(self, branch: str, limit: int = 5) -> list[dict]:
        prs = self._json(["pr", "list", "--head", branch, "--state", "all", "--limit", str(limit),
                          "--json", "number,state,title,isCrossRepository"])
        return [self.record(p) for p in prs]

    def prs_naming(self, text: str, limit: int = 50) -> list[dict]:
        """PRs in any state whose title or body the forge's search matches `text`: a superset
        (the search splits words), so the caller filters on what it wants exactly."""
        prs = self._json(["pr", "list", "--state", "all", "--search", f'"{text}" in:title,body',
                          "--limit", str(limit), "--json", "number,state,title,body,headRefName,url,mergeCommit"])
        return [self.record(p) for p in prs]

    def merged_since(self, when: str, limit: int) -> list[dict]:
        prs = self._json(["pr", "list", "--state", "merged", "--search", f"merged:>={when}",
                          "--limit", str(limit), "--json", "number,mergeCommit"])
        return [self.record(p) for p in prs]

    def open_prs(self, limit: int, timeout: float) -> list[dict]:
        """Open PRs, oldest first (so a limit can never drop the stalest), each with
        created_at, draft and its comments as {trusted, body} — trusted when the author has
        a say in the repo."""
        # oldest first, so the limit can never drop the stalest PR — the one TD-052 is for
        prs = json.loads(self._run(["pr", "list", "--state", "open", "--limit", str(limit),
                                    "--search", "sort:created-asc",
                                    "--json", "number,title,createdAt,isDraft,comments,"
                                    "baseRefName,headRefOid"],
                                   timeout=timeout, env=_QUIET) or "[]")
        out = []
        for p in prs:
            rec = self.record(p)
            rec["created_at"] = p.get("createdAt")
            rec["draft"] = bool(p.get("isDraft"))
            rec["comments"] = [
                {"trusted": c.get("authorAssociation") in ("OWNER", "MEMBER", "COLLABORATOR"),
                 "body": c.get("body")}
                for c in p.get("comments") or []]
            out.append(rec)
        return out

    def comments(self, n: int) -> list[dict]:
        """[{author, created_at, updated_at, body}], oldest first as the forge lists them."""
        raw = self._json(["api", "--paginate", f"repos/{{owner}}/{{repo}}/issues/{n}/comments"])
        return [{"author": (c.get("user") or {}).get("login"), "created_at": c.get("created_at"),
                 "updated_at": c.get("updated_at"), "body": c.get("body")} for c in raw]

    def commit_parents(self, sha: str) -> int:
        return len(self._json(["api", f"repos/{{owner}}/{{repo}}/commits/{sha}"]).get("parents", []))

    def commit_list(self, n: int) -> list[dict]:
        """The PR's commits, oldest first, as squash_message() takes them (TD-232). GitHub's list
        stops at 250, so its length is compared with the PR's own `commits` count: a mismatch raises
        ForgeUnreadable, and a longer PR is never squashed with part of its trailers."""
        try:
            raw = _pages(self._run(["api", "--paginate", f"repos/{{owner}}/{{repo}}/pulls/{n}/commits"]))
        except ValueError as e:
            raise ForgeUnreadable(f"{self.cli} gave unparseable JSON ({e})") from None
        count = self._json(["api", f"repos/{{owner}}/{{repo}}/pulls/{n}"]).get("commits")
        if not isinstance(count, int) or count != len(raw):
            raise ForgeUnreadable(f"{self.ref(n)} lists {len(raw)} commit(s) but counts {count} — "
                                  "not every commit could be read")
        out = []
        for c in raw:
            commit = c.get("commit") or {}
            author = commit.get("author") or {}
            out.append({"message": commit.get("message") or "", "author_name": author.get("name") or "",
                        "author_email": author.get("email") or ""})
        return out

    # -- CI ----------------------------------------------------------------------------------

    def check_runs(self, sha: str) -> list[dict]:
        """[{name, status, conclusion}] for every check run on sha. A job Actions refused to
        start (the account's billing or spending limit, TD-115) is
        reported as conclusion "failure" with no steps; only its annotation says why. Such a
        run's conclusion is "not_run" and its "why" is that annotation, which the ci row names
        as no evidence, never as a red build — GitLab's no-jobs pipeline, read the same way."""
        # object-shaped endpoint: --paginate walks the pages, --jq flattens each page's runs to one object per line
        try:
            runs = self._lines(["api", "--paginate",
                                f"repos/{{owner}}/{{repo}}/commits/{sha}/check-runs?per_page=100",
                                "--jq", ".check_runs[]"])
        except ForgeUnreadable as e:
            # 403 is the token's permission (TD-156); a rate limit answers 403 too and is not.
            # 404 and 422 (no such commit) stay unreadable, as does a statuses read that fails.
            if "HTTP 403" not in str(e) or "rate limit" in str(e).lower():
                raise
            raise ChecksForbidden(str(e), self.statuses(sha)) from None
        for r in runs:
            if r.get("conclusion") == "failure" and (r.get("output") or {}).get("annotations_count"):
                why = self._not_started(r.get("id"))
                if why:
                    r["conclusion"], r["why"] = "not_run", why
        # A commit status (precheck's cadence/precheck, TD-117, or any integration's) is not a
        # check run on GitHub: read beside them, so the ci row sees every verdict on the head.
        return runs + self.statuses(sha)

    def statuses(self, sha: str) -> list[dict]:
        """[{name, status, conclusion, kind}] — the latest commit status per context on sha
        (GitHub's combined status), in check-run shape: success is success, failure and
        error are failure, pending is still running."""
        out = []
        for st in self._lines(["api", f"repos/{{owner}}/{{repo}}/commits/{sha}/status?per_page=100",
                               "--jq", ".statuses[]"]):
            state = st.get("state")
            out.append({"name": st.get("context"), "kind": "status",
                        "status": "completed" if state in ("success", "failure", "error") else "in_progress",
                        "conclusion": {"success": "success", "failure": "failure", "error": "failure"}.get(state or ""),
                        "description": st.get("description")})
        return out

    # A private repo on a plan with neither branch protection nor rulesets answers this 403 to the
    # rulesets read and to /protection (read live 2026-10-28, ShiftLead/agent-cadence; the branch
    # itself reads 200, protection disabled): nothing can be required there.
    PLAN_LACKS = "Upgrade to GitHub Pro"

    def required_checks(self, branch: str) -> list[str]:
        """The check names GitHub requires on `branch` before a merge (TD-178): branch
        protection's required status checks, read from the branch itself (which needs no admin,
        where /protection does), and each ruleset's `required_status_checks` rule. [] is nothing
        required, and so is the plan's 403 (PLAN_LACKS); any other failure raises."""
        names, _ = self._protection("{owner}/{repo}", branch)
        for _, checks in self._check_rules("{owner}/{repo}", branch) or []:
            names |= checks
        return sorted(names)

    def _protection(self, repo: str, branch: str) -> tuple[set[str], str | None]:
        """What branch protection requires on `branch`, and on whom: `everyone`, or `non_admins` where
        an admin may merge past it (read live on public repos, 2026-12-26). The plan's 403 is nothing required."""
        try:
            br = self._json(["api", f"repos/{repo}/branches/{quote(branch, safe='/')}"])
        except ForgeUnreadable as e:
            if self.PLAN_LACKS not in str(e):
                raise
            br = {}
        prot = (br or {}).get("protection") or {}
        if not prot.get("enabled"):
            return set(), None
        rsc = prot.get("required_status_checks") or {}
        return ({c for c in rsc.get("contexts") or [] if c}
                | {c["context"] for c in rsc.get("checks") or [] if c.get("context")}), rsc.get("enforcement_level")

    def _check_rules(self, repo: str, branch: str) -> list[tuple[int | None, set[str]]] | None:
        """(its ruleset's id, the check names) for each active rule on `branch` that requires checks,
        whichever ruleset holds it, an organization's included. None where the plan has no rulesets."""
        try:
            rules = self._lines(["api", "--paginate", f"repos/{repo}/rules/branches/{quote(branch, safe='/')}?per_page=100",
                                 "--jq", ".[]"])
        except ForgeUnreadable as e:
            if self.PLAN_LACKS not in str(e):
                raise
            return None
        return [(r.get("ruleset_id"),
                 {c["context"] for c in (r.get("parameters") or {}).get("required_status_checks") or [] if c.get("context")})
                for r in rules if r.get("type") == "required_status_checks"]

    # -- the forge holding the merge gate (cadence.md §4.7, TD-427) -----------------------------

    gate_refuses = (f"{GATE}: GitHub will refuse, from everyone, a direct push to the default branch of any commit without a passing "
                    f"{PRECHECK} (a sweep's stamp, cadence.md §4.3; a service account's append, §4.4; a tool's direct edit, "
                    "§4.5), and the merge of any pull request whose head has none, a tool's own included where it does not "
                    "write the status before it merges.")
    GATE_RULESET = {
        "name": f"{PRECHECK} required", "target": "branch", "enforcement": "active", "bypass_actors": [],
        "conditions": {"ref_name": {"include": ["~DEFAULT_BRANCH"], "exclude": []}},
        "rules": [{"type": "required_status_checks",
                   "parameters": {"strict_required_status_checks_policy": False,
                                  "required_status_checks": [{"context": PRECHECK}]}}]}
    # GitHub's ids for a repo's own roles, as a ruleset's bypass list gives them
    ROLES = MappingProxyType({2: "maintain", 4: "write", 5: "admin"})

    def _ruleset_past(self, repo: str, ruleset: int | None) -> list[str]:
        """Who the ruleset lets past, in words; ForgeUnreadable where its answer does not say, which is
        what a login that may not see the list gets, and is not an empty list."""
        held = self._object(self._run(["api", f"repos/{repo}/rulesets/{ruleset}"], env=_QUIET))
        actors = held.get("bypass_actors")
        if not isinstance(actors, list):
            raise ForgeUnreadable(f"ruleset {show(held.get('name') or ruleset)} does not say who may bypass it (an admin can see it)")
        out = []
        for a in actors:
            kind, one = (a.get("actor_type"), a.get("actor_id")) if isinstance(a, dict) else (None, None)
            who = (f"the repo's {self.ROLES[one]} role" if kind == "RepositoryRole" and isinstance(one, int) and one in self.ROLES
                   else "the organization's admins" if kind == "OrganizationAdmin"
                   else f"{kind or 'an actor of no type'}{f' {one}' if one is not None else ''}")
            out.append(f"{who} (ruleset {show(held.get('name') or ruleset)})")
        return out

    def _protection_past(self, repo: str, branch: str) -> list[str] | None:
        """Who branch protection's own requirement lets past; None where it does not require the status."""
        try:
            names, on = self._protection(repo, branch)
        except ForgeUnreadable as e:
            raise ForgeUnreadable(f"branch protection: {e}") from None
        if PRECHECK not in names:
            return None
        if on not in ("everyone", "non_admins"):
            raise ForgeUnreadable(f"branch protection requires it and does not say of whom ({show(on)})")
        return [] if on == "everyone" else ["the repo's admins (branch protection)"]

    def _gate(self, slug: str) -> Scan:
        """ok on the first rule that requires the status and lets nobody past, whatever else cannot be read."""
        past: list[str] = []
        unread: list[str] = []
        branch = self.repo_info(slug)["default_branch"]
        rules: list[tuple[int | None, set[str]]] | None = []
        try:
            rules = self._check_rules(slug, branch)
        except ForgeUnreadable as e:
            unread.append(f"the rules on {branch}: {e}")
        asks = [partial(self._protection_past, slug, branch),
                *(partial(self._ruleset_past, slug, i) for i in dict.fromkeys(i for i, names in rules or [] if PRECHECK in names))]
        for ask in asks:
            try:
                who = ask()
            except ForgeUnreadable as e:
                unread.append(str(e))
                continue
            if who == []:
                return Scan(GATE, "ok", "required, and nobody may bypass it")
            past += who or []
        if unread:
            return Scan(GATE, "unreadable", "; ".join(unread))
        if rules is None:
            return Scan(GATE, "n/a", "this repo's plan has no rulesets: the merge check alone holds the gate")
        return Scan(GATE, "drift", f"required, but these may bypass it: {', '.join(past)}" if past
                    else f"nothing on {branch} requires {PRECHECK}")

    def _write_gate(self, slug: str) -> str | None:
        """A ruleset of its own: GitHub applies every ruleset that matches, so those there stay as they are."""
        rc, out, err = self.call(["api", "-X", "POST", f"repos/{slug}/rulesets", "--input", "-"],
                                 env=_QUIET, stdin=json.dumps(self.GATE_RULESET))
        return (f"{self._said(rc, out, err)} (if a ruleset named {show(self.GATE_RULESET['name'])} is there already, "
                "changed since it was added, mend or delete that one)") if rc else None

    def named_status(self, sha: str, name: str) -> list[dict]:
        """The latest status called `name` on sha — on GitHub check_runs already lists every
        status, so this only re-reads them (TD-118's GitLab needs the call)."""
        return [st for st in self.statuses(sha) if st.get("name") == name]

    def set_status(self, sha: str, ok: bool, context: str, description: str, target_url: str | None = None) -> None:
        """Record a commit status on sha (TD-117): no Actions minutes, and it stays on the
        commit after the session ends. GitHub caps the description at 140 characters; `target_url`
        is where the status links to (TD-303)."""
        self._run(["api", "-X", "POST", f"repos/{{owner}}/{{repo}}/statuses/{sha}",
                   "-f", f"state={'success' if ok else 'failure'}", "-f", f"context={context}",
                   "-f", f"description={fit(description, self.STATUS_LIMIT)}",
                   *(["-f", f"target_url={target_url}"] if target_url else [])], env=_QUIET)

    def _comment(self, endpoint: str, body: str) -> str:
        url = self._object(self._run(["api", "-X", "POST", endpoint, "-f", f"body={body}"], env=_QUIET)).get("html_url")
        if not url:
            raise ForgeUnreadable("gh gave no html_url for the new comment")
        return str(url)

    def post_pr_comment(self, n: int, body: str) -> str:
        """Post ``body`` as a comment on PR ``n``; its URL (TD-303)."""
        return self._comment(f"repos/{{owner}}/{{repo}}/issues/{int(n)}/comments", body)

    def post_commit_comment(self, sha: str, body: str) -> str:
        """Post ``body`` as a comment on the commit ``sha``; its URL (TD-303)."""
        return self._comment(f"repos/{{owner}}/{{repo}}/commits/{sha}/comments", body)

    @staticmethod
    def head_ref(n: int) -> str:
        """The ref origin serves a PR's head under — a fork's head included."""
        return f"refs/pull/{int(n)}/head"

    def _not_started(self, run_id: int | None) -> str | None:
        """The annotation saying Actions never started this check run's job, or None. An
        unreadable answer is None: the run stays red, as it read before."""
        if run_id is None:
            return None
        try:
            notes = self._json(["api", f"repos/{{owner}}/{{repo}}/check-runs/{int(run_id)}/annotations"])
        except (ForgeUnreadable, ValueError, TypeError):
            return None
        for a in notes if isinstance(notes, list) else []:
            msg = (a.get("message") or "").strip() if isinstance(a, dict) else ""
            if msg.startswith(_NOT_STARTED):
                return msg
        return None

    def ci_runs_registered(self, sha: str) -> list[dict]:
        """[{status, conclusion}] of the workflow runs registered for sha — a run may exist
        before its check runs do (TD-079)."""
        return self._lines(["api", f"repos/{{owner}}/{{repo}}/actions/runs?head_sha={sha}&per_page=20",
                            "--jq", ".workflow_runs[] | {status, conclusion}"])

    def ci_active_workflows(self) -> int:
        return int(self._run(["api", "repos/{owner}/{repo}/actions/workflows", "--jq",
                              '[.workflows[] | select(.state == "active")] | length']).strip() or 0)

    # -- settings ----------------------------------------------------------------------------

    def repo_settings(self, slug: str) -> tuple[int, str, str]:
        """(rc, the repo's JSON, stderr) — the settings line reads the fields it wants."""
        return self.call(["api", f"repos/{slug}"])

    def settings_lines(self, slug: str) -> str:
        """One "name=value" line per wanted setting, as the API gives it (null unreadable)."""
        jq = ",\n".join(f'        "{k}=\\(.{k})"' for k in self.settings_wanted)
        return self._run(["api", f"repos/{slug}", "--jq", "\n" + jq])

    def patch_settings(self, slug: str, pairs: list[str]) -> None:
        args = ["api", "-X", "PATCH", f"repos/{slug}"]
        for p in pairs:
            args += ["-F", p]
        self._run(args)

    # -- the forge's own scanning (cadence.md §4.7, TD-372) ------------------------------------

    @staticmethod
    def secret_scans(repo: dict) -> list[Scan]:
        """Secret scanning and push protection, from the repo's JSON: wanted on a public repo, where they are
        free. The attention report's settings line and scanning() both read this one copy."""
        vis = repo.get("visibility")
        held = repo.get("security_and_analysis")
        out = []
        for name in GitHub.SECRETS:
            one = held.get(name) if isinstance(held, dict) else None
            status = one.get("status") if isinstance(one, dict) else None
            if vis not in ("public", "private", "internal"):
                out.append(Scan(name, "unreadable", "the forge gave no visibility for this repo"))
            elif status == "enabled":
                out.append(Scan(name, "ok", "enabled"))
            elif vis != "public":
                out.append(Scan(name, "n/a", f"paid on {'an internal' if vis == 'internal' else 'a private'} repo: yours to turn on"))
            elif status == "disabled":
                out.append(Scan(name, "drift", "disabled (cadence: enabled on a public repo)"))
            else:
                out.append(Scan(name, "unreadable", "not shown to this token (an admin can see it)" if status is None
                                else f"the forge says {show(status)}, neither enabled nor disabled"))
        return out

    def _alerts(self, slug: str, admin: bool) -> Scan:
        name = "dependency_alerts"
        # -i, since only the status line tells a 204 (on) from any other answer; 404 is off, and is also
        # what a reader who is no admin gets
        rc, out, err = self.call(["api", "-i", f"repos/{slug}/vulnerability-alerts"], env=_QUIET)
        m = re.match(r"HTTP/\S+ (\d{3})\b", out)
        code = m.group(1) if m else None
        if code == "204":
            return Scan(name, "ok", "on")
        if code == "404" and admin:
            return Scan(name, "drift", "off (cadence: on)")
        if code == "404":
            return Scan(name, "unreadable", "404, which says off only to an admin of the repo, and this token is not one's")
        return Scan(name, "unreadable", self._said(rc, "", err) if rc else f"the forge answered {code or 'with no status'}, neither 204 nor 404")

    def scanning(self, slug: str) -> list[Scan]:
        rc, out, err = self.repo_settings(slug)
        try:
            if rc != 0:
                raise ForgeUnreadable(self._said(rc, out, err))
            repo = self._object(out)
        except ForgeUnreadable as e:
            return [Scan(n, "unreadable", str(e)) for n in (*self.SECRETS, "dependency_alerts")]
        perms = repo.get("permissions")
        return [*self.secret_scans(repo),
                self._alerts(slug, isinstance(perms, dict) and perms.get("admin") is True)]

    def _write_scans(self, slug: str, names: list[str]) -> dict[str, str | None]:
        done: dict[str, str | None] = {}
        secrets = [n for n in names if n in self.SECRETS]
        if secrets:
            body = {"security_and_analysis": {n: {"status": "enabled"} for n in secrets}}
            rc, out, err = self.call(["api", "-X", "PATCH", f"repos/{slug}", "--input", "-"],
                                     env=_QUIET, stdin=json.dumps(body))
            done.update(dict.fromkeys(secrets, self._said(rc, out, err) if rc else None))
        if "dependency_alerts" in names:
            rc, out, err = self.call(["api", "-X", "PUT", f"repos/{slug}/vulnerability-alerts"], env=_QUIET)
            done["dependency_alerts"] = self._said(rc, out, err) if rc else None
        return done

    # -- the remote tier (budgeted; each returns (rc, out, err) as the tier reads it) --------

    def whoami(self) -> tuple[int, str, str]:
        return self.call(["api", "user", "--jq", ".login"])

    def owners(self) -> tuple[int, str, str]:
        return self.call(["api", "user/orgs", "--jq", ".[].login"])

    def list_repos(self, owner: str, limit: int) -> tuple[int, str, str]:
        """JSON [{name, archived}] on rc 0."""
        rc, out, err = self.call(["repo", "list", owner, "--json", "nameWithOwner,isArchived",
                                  "--limit", str(limit)])
        if rc == 0:
            try:
                out = json.dumps([{"name": r["nameWithOwner"], "archived": bool(r.get("isArchived"))}
                                  for r in json.loads(out)])
            except (ValueError, KeyError, TypeError):
                pass   # the caller reports it unparseable
        return rc, out, err

    def read_file(self, repo: str, path: str) -> tuple[int, str, str]:
        """The file's text on rc 0; rc NOT_FOUND when the forge says there is none."""
        rc, out, err = self.call(["api", f"repos/{repo}/contents/{path}",
                                  "-H", "Accept: application/vnd.github.raw"])
        return (NOT_FOUND if rc > 0 and "HTTP 404" in err else rc), out, err

    def list_dir(self, repo: str, path: str) -> tuple[int, list[str], str]:
        """The names in the directory ``path`` on the default branch, sorted, a directory's ending in ``/``
        (TD-266: a v3 board is a directory). rc NOT_FOUND when there is no directory there — none at all, or a
        file. The contents API answers a directory with its JSON listing (up to 1,000 entries)."""
        rc, out, err = self.call(["api", f"repos/{repo}/contents/{path}"])
        if rc > 0 and "HTTP 404" in err:
            return NOT_FOUND, [], err
        if rc != 0:
            return rc, [], err
        try:
            listed = json.loads(out)
        except ValueError as e:
            return 1, [], f"{self.cli} gave unparseable JSON ({e})"
        if not isinstance(listed, list):
            return NOT_FOUND, [], f"{path} is not a directory"
        return 0, _names(listed, "dir"), ""

    # -- event checks (TD-219): each a read of one fact, ForgeUnreadable when it cannot be read --

    def _absent(self, args: list[str], codes: tuple[int, ...] = (404,)) -> str | None:
        """stdout of one call; None when the forge answers it has no such thing (an HTTP status in
        ``codes``); ForgeUnreadable for anything else, output that is not text included."""
        try:
            rc, out, err = self.call(args, env=_QUIET)
        except (UnicodeDecodeError, UnicodeEncodeError) as e:   # a binary or non-UTF-8 answer: unreadable, never a crash
            raise ForgeUnreadable(f"{self.cli} gave output that is not UTF-8 text ({e.reason})") from None
        if rc == 0:
            return out
        if rc > 0 and any(f"HTTP {c}" in err for c in codes):
            return None
        msg = (err or out).strip()
        raise ForgeUnreadable(msg.splitlines()[-1] if msg else f"{self.cli} failed")

    def _object(self, out: str) -> dict:
        try:
            r = json.loads(out)
        except ValueError as e:
            raise ForgeUnreadable(f"{self.cli} gave unparseable JSON ({e})") from None
        if not isinstance(r, dict):
            raise ForgeUnreadable(f"{self.cli} gave {type(r).__name__}, not an object")
        return r

    def repo_info(self, slug: str) -> dict:
        """{visibility: public | private | internal, default_branch} of ``slug``. A repo the forge
        will not show is unreadable, never absent: GitHub answers 404 for missing and forbidden alike."""
        out = self._absent(["api", f"repos/{slug}"])
        if out is None:
            raise ForgeUnreadable(f"{slug}: not found, or not visible to this token")
        r = self._object(out)
        vis = str(r.get("visibility") or ("private" if r.get("private") else "")).lower()
        if vis not in ("public", "private", "internal") or not r.get("default_branch"):
            raise ForgeUnreadable(f"{slug}: the forge gave no visibility or default branch")
        return {"visibility": vis, "default_branch": r["default_branch"]}

    def pr_state_of(self, slug: str, n: int) -> str:
        """merged | closed | open of PR ``n`` in ``slug``; a PR not found is unreadable (§4.2: an error)."""
        out = self._absent(["api", f"repos/{slug}/pulls/{int(n)}"])
        if out is None:
            raise ForgeUnreadable(f"{slug}#{int(n)}: not found, or not visible to this token")
        r = self._object(out)
        if r.get("merged") or r.get("merged_at"):
            return "merged"
        state = str(r.get("state") or "").lower()
        if state not in ("open", "closed"):
            raise ForgeUnreadable(f"{slug}#{int(n)}: the forge gave state {state!r}")
        return state

    def ref_sha(self, slug: str, ref: str) -> str | None:
        """The commit ``ref`` (a branch, a tag, a sha) names in ``slug``; None when it names none."""
        # 422 is GitHub's "No commit found for SHA" for a ref it cannot resolve: not there yet
        out = self._absent(["api", f"repos/{slug}/commits/{quote(ref, safe='/')}", "--jq", ".sha"], (404, 422))
        if out is None:
            return None
        sha = out.strip()
        if not re.fullmatch(r"[0-9a-f]{40}", sha):
            raise ForgeUnreadable(f"{slug}@{ref}: the forge gave no commit ({sha[:60]!r})")
        return sha

    def file_at(self, slug: str, path: str, sha: str) -> str | None:
        """The text of ``path`` at commit ``sha`` in ``slug``; None when the commit has no such file.
        A directory is unreadable, not a file: the raw media type still answers it with its listing."""
        out = self._absent(["api", f"repos/{slug}/contents/{quote(path, safe='/')}?ref={sha}",
                            "-H", "Accept: application/vnd.github.raw"])
        try:
            listing = json.loads(out) if out is not None and out.lstrip().startswith("[") else None
        except ValueError:
            listing = None
        if isinstance(listing, list) and listing and all(
                isinstance(x, dict) and {"type", "path", "sha"} <= set(x) for x in listing):
            raise ForgeUnreadable(f"{slug}: {path} at {sha[:12]} is a directory, not a file")
        return out

    def includes(self, slug: str, sha: str, commit: str) -> bool | None:
        """Whether ``commit`` is an ancestor of (or is) ``sha`` in ``slug``; None when the forge knows no
        such commit."""
        out = self._absent(["api", f"repos/{slug}/compare/{commit}...{sha}", "--jq", ".status"])
        if out is None:
            return None
        status = out.strip()
        if status not in ("ahead", "identical", "behind", "diverged"):
            raise ForgeUnreadable(f"{slug}: compare gave status {status!r}")
        return status in ("ahead", "identical")

    # Read from ShiftLead/agent-cadence with gh 2.46, 2026-12-26: a merged PR is listed for its head and for
    # its earlier commits, which no branch holds any more; a sha GitHub does not know answers 422.
    def prs_with_commit(self, sha: str) -> list[dict] | None:
        """The PRs, in any state, that hold commit ``sha`` in the repo here, each {number, ref, state, base,
        base_repo, head_sha}; None when the forge knows no such commit (it was never pushed)."""
        out = self._absent(["api", f"repos/{self.slug or '{owner}/{repo}'}/commits/{sha}/pulls?per_page=100"], (422,))
        if out is None:
            return None
        return [{"number": p.get("number"), "ref": self.ref(p.get("number")),
                 "state": "merged" if p.get("merged_at") else str(p.get("state") or "").lower(),
                 "base": (p.get("base") or {}).get("ref"),
                 "base_repo": ((p.get("base") or {}).get("repo") or {}).get("full_name"),
                 "head_sha": (p.get("head") or {}).get("sha")} for p in _objects(out, self.cli)]

    def open_prs_files(self, limit: int = 100) -> list[dict]:
        """Open PRs of the repo here, each ``{number, head, files, files_cut, body, author, cross_repo}`` (the gate
        sweep's idempotency, TD-219): ``files_cut`` as pr()'s, so that one PR whose files cannot all be read stops no
        caller, ``author`` a login, ``cross_repo`` whether the head is a fork's."""
        out = []
        for p in self._json(["pr", "list", "--state", "open", "--limit", str(limit),
                             "--json", "number,headRefName,files,changedFiles,body,author,isCrossRepository"]):
            files, cut = self._files(p)
            out.append({"number": p.get("number"), "head": p.get("headRefName"), "files": files, "files_cut": cut,
                        "body": p.get("body"), "author": (p.get("author") or {}).get("login"),
                        "cross_repo": p.get("isCrossRepository")})
        return out

    def pr_diff(self, n: int) -> str:
        return self._run(["pr", "diff", str(int(n))], env=_QUIET)

    def create_pr(self, head: str, base: str, title: str, body: str) -> str:
        """Open a PR from the pushed ``head`` onto ``base``; its URL."""
        return self._run(["pr", "create", "--head", head, "--base", base, "--title", title, "--body", body],
                         env=_QUIET).strip().splitlines()[-1]


# --- GitLab -----------------------------------------------------------------------------


# The squash template the cadence wants (cadence.md §4.2, read 2026-10-13): the subject ends
# "(!N)", the body carries every commit's message, trailers included. `%{co_authored_by}`
# would name the commits' authors, not their Co-Authored-By: lines, so it is not used.
GITLAB_SQUASH_TEMPLATE = "%{title} (%{local_reference})\n\n%{all_commits}"
# The scanners a project's licence allows (cadence.md §4.7, TD-372): Ultimate's list holds DEPENDENCY_SCANNING.
_SCANNERS = "query($path: ID!) { project(fullPath: $path) { securityScanners { available } } }"
_NEEDS_ULTIMATE = "needs GitLab Ultimate"
_ADD_JOB = "add to .gitlab-ci.yml, by a pull request:\ninclude:\n  - template: "
_SECRET_CURE = (_ADD_JOB + "Jobs/Secret-Detection.gitlab-ci.yml\n(a repo with merge request pipelines alone also sets the "
                "variable AST_ENABLE_MR_PIPELINES to \"true\", or the job never runs)")
_DEPENDENCY_CURE = _ADD_JOB + "Jobs/Dependency-Scanning.v2.gitlab-ci.yml"
# A pipeline's status, as a check run's (status, conclusion).
_PIPELINE = {"success": ("completed", "success"), "failed": ("completed", "failure"),
             "canceled": ("completed", "cancelled"), "skipped": ("completed", "skipped"),
             "manual": ("completed", "action_required")}


# Why GitLab failed a job that no runner ever ran, and what was wanting (TD-470; the names read in its source at
# 19.0 and 19.7). The first and the fourth are also given to a job that did run, which has a `started_at`.
_NEVER_STARTED = {"ci_quota_exceeded": "compute minutes", "stuck_pending_no_matching_runners": "a runner",
                  "stuck_pending_with_matching_runners": "a runner", "stuck_or_timeout_failure": "a runner",
                  "no_matching_runner": "a runner"}


# A GitLab commit status's state in check-run shape (TD-118); pending, running and created
# are still running.
_STATUS = {"success": ("completed", "success"), "failed": ("completed", "failure"),
           "canceled": ("completed", "cancelled"), "skipped": ("completed", "skipped"),
           "manual": ("completed", "action_required")}   # as _PIPELINE reads a manual one


class GitLab(_CLI):
    """`glab` against GitLab (TD-104), built on what a real project returned (glab 1.123.0,
    gitlab.com, 2026-10-13: the plan's *GitLab, as read*). Every call is `glab api` against
    the REST endpoints with the project named outright (`projects/<group%2Frepo>`, on
    `--hostname`), never glab's cwd placeholders, so a call answers for the repo the slug
    names wherever it runs."""
    STATUS_LIMIT = 255   # a commit status's description (a longer one is refused)

    name = "gitlab"
    cli = "glab"
    # The cadence's template marks a squash "(!N)"; a merge_method=merge project's merge
    # commit is "Merge branch '…' into '…'", which a local merge also writes, so it is not
    # matched here — it is in the merged list whenever the forge can be read.
    subject_re = re.compile(r"\(!\d+\)$")
    settings_wanted = {"merge_method": "ff", "squash_option": "always",
                       "remove_source_branch_after_merge": True,
                       "squash_commit_template": GITLAB_SQUASH_TEMPLATE}
    auto_delete = "remove_source_branch_after_merge"

    def __init__(self, slug: str | None = None, **kw):  # noqa: ANN003 — _CLI's own
        super().__init__(slug=slug, **kw)
        host, _, path = (slug or "").partition("/")
        self.host, self.path = host or "gitlab.com", path
        self.project = f"projects/{quote(path, safe='')}"

    @property
    def not_squash_hint(self) -> str:
        """What a merge that is not a squash says after itself on GitLab."""
        here = str(Path(__file__).resolve().parent)
        if here not in sys.path:
            sys.path.insert(0, here)
        import cadence_config as C  # sibling SYNC script, imported here: forge.py also runs with no sibling beside it
        return (" — a merge_method = merge project lands a merge commit around the squash; the cadence wants "
                f"merge_method ff with squash_option always ({C.script_command('adopt_repo_settings.sh')})")

    @staticmethod
    def ref(n: int | None) -> str:
        return f"!{n}"

    @staticmethod
    def retarget_hint(n: int, base: str) -> str:
        return f"`glab mr update {n} --target-branch {base}`"

    @staticmethod
    def landed_pr_hint(branch: str) -> str:
        return f"glab mr list --source-branch {branch} --merged"

    def auth_scope(self) -> list[str]:
        return ["--hostname", self.host]

    def _api(self, endpoint: str, *extra: str) -> list[str]:
        return ["api", "--hostname", self.host, endpoint, *extra]

    def _get(self, endpoint: str, paginate: bool = False) -> Any:   # as _json(): the endpoint decides its shape
        if not paginate:
            return self._json(self._api(endpoint))
        try:
            return _pages(self._run(self._api(endpoint, "--paginate")))
        except ValueError as e:
            raise ForgeUnreadable(f"{self.cli} gave unparseable JSON ({e})") from None

    # -- MRs ---------------------------------------------------------------------------------

    @classmethod
    def record(cls, m: dict) -> dict:
        """GitLab's MR JSON as the neutral record. Under ff + always-squash the landed commit
        is squash_commit_sha and merge_commit_sha is empty ("" from one MR, null in a list)."""
        n = m.get("iid")
        state = str(m.get("state") or "")
        return {
            "number": n,
            "ref": cls.ref(n),
            "url": m.get("web_url"),
            "state": {"opened": "open", "locked": "open"}.get(state, state),  # merged | closed
            "title": m.get("title"),
            "body": m.get("description"),
            "base": m.get("target_branch"),
            "head": m.get("source_branch"),
            "head_sha": m.get("sha"),
            "cross_repo": (m["source_project_id"] != m["target_project_id"]
                           if m.get("source_project_id") and m.get("target_project_id") else None),
            "merged_at": m.get("merged_at"),
            "merge_sha": m.get("merge_commit_sha") or m.get("squash_commit_sha") or None,
            "files": [],
            "files_cut": None,   # pr() reads every page
            "updated_at": m.get("updated_at"),
            "created_at": m.get("created_at"),
            "draft": bool(m.get("draft")),
        }

    def pr(self, n: int) -> dict:
        rec = self.record(self._get(f"{self.project}/merge_requests/{int(n)}"))
        diffs = self._get(f"{self.project}/merge_requests/{int(n)}/diffs?per_page=100", paginate=True)
        rec["files"] = [d.get("new_path") for d in diffs or []]
        return rec

    # -- event checks and the gate sweep's MRs (TD-228; ledgerboard's target design §4.2) ------
    # Read from gitlab-org/gitlab-test with glab 1.123.0, 2026-11-05: a project, MR, commit or
    # file the token cannot see or that is not there answers 404 ("404 … Not Found", the words on
    # stderr ending "(HTTP 404)"); merge_base with a ref it cannot resolve answers 400 ("Could
    # not find ref"); files/<path>/raw on a directory answers 404 like a missing file.

    def _absent(self, endpoint: str, codes: tuple[int, ...] = (404,)) -> str | None:
        """stdout of one GET; None when GitLab answers it has no such thing (an HTTP status in
        ``codes``); ForgeUnreadable for anything else, output that is not text included."""
        try:
            rc, out, err = self.call(self._api(endpoint), env=_QUIET_GLAB)
        except (UnicodeDecodeError, UnicodeEncodeError) as e:
            raise ForgeUnreadable(f"{self.cli} gave output that is not UTF-8 text ({e.reason})") from None
        if rc == 0:
            return out
        if rc > 0 and any(f"HTTP {c}" in err for c in codes):
            return None
        msg = (err or out).strip()
        raise ForgeUnreadable(msg.splitlines()[-1] if msg else f"{self.cli} failed")

    def _object(self, out: str) -> dict:
        try:
            r = json.loads(out)
        except ValueError as e:
            raise ForgeUnreadable(f"{self.cli} gave unparseable JSON ({e})") from None
        if not isinstance(r, dict):
            raise ForgeUnreadable(f"{self.cli} gave {type(r).__name__}, not an object")
        return r

    def repo_info(self, slug: str) -> dict:
        """{visibility: public | private | internal, default_branch} of ``slug`` (``host/group/repo``).
        A project GitLab will not show is unreadable, never absent: 404 is missing and forbidden alike."""
        g = self._project_for(slug)
        out = g._absent(g.project)
        if out is None:
            raise ForgeUnreadable(f"{slug}: not found, or not visible to this token")
        r = g._object(out)
        vis = str(r.get("visibility") or "").lower()
        if vis not in ("public", "private", "internal") or not r.get("default_branch"):
            raise ForgeUnreadable(f"{slug}: the forge gave no visibility or default branch")
        return {"visibility": vis, "default_branch": r["default_branch"]}

    def pr_state_of(self, slug: str, n: int) -> str:
        """merged | closed | open of MR ``!n`` in ``slug`` (opened and locked are open); one not found
        is unreadable (§4.2: an error)."""
        g = self._project_for(slug)
        out = g._absent(f"{g.project}/merge_requests/{int(n)}")
        if out is None:
            raise ForgeUnreadable(f"{slug}!{int(n)}: not found, or not visible to this token")
        state = str(g._object(out).get("state") or "").lower()
        state = {"opened": "open", "locked": "open"}.get(state, state)
        if state not in ("merged", "closed", "open"):
            raise ForgeUnreadable(f"{slug}!{int(n)}: the forge gave state {state!r}")
        return state

    def ref_sha(self, slug: str, ref: str) -> str | None:
        """The commit ``ref`` (a branch, a tag, a sha) names in ``slug``; None when it names none."""
        g = self._project_for(slug)
        out = g._absent(f"{g.project}/repository/commits/{quote(ref, safe='')}")
        if out is None:
            return None
        sha = str(g._object(out).get("id") or "")
        if not re.fullmatch(r"[0-9a-f]{40}", sha):
            raise ForgeUnreadable(f"{slug}@{ref}: the forge gave no commit ({sha[:60]!r})")
        return sha

    def file_at(self, slug: str, path: str, sha: str) -> str | None:
        """The text of ``path`` at commit ``sha`` in ``slug``; None when the commit has no such file. GitLab
        answers a directory's raw read with the same 404 as a missing file, so a 404 asks the tree too:
        a directory is unreadable, not a file, as on GitHub (a tree answer is a non-empty list)."""
        g = self._project_for(slug)
        ref = quote(sha, safe='')
        out = g._absent(f"{g.project}/repository/files/{quote(path, safe='')}/raw?ref={ref}")
        if out is None:
            tree = g._absent(f"{g.project}/repository/tree?{urlencode({'path': path, 'ref': sha, 'per_page': 1})}")
            try:
                listing = json.loads(tree) if tree is not None else None
            except ValueError:
                listing = None
            if isinstance(listing, list) and listing:
                raise ForgeUnreadable(f"{slug}: {path} at {sha[:12]} is a directory, not a file")
        return out

    def includes(self, slug: str, sha: str, commit: str) -> bool | None:
        """Whether ``commit`` is an ancestor of (or is) ``sha`` in ``slug``: their merge base is ``commit``
        itself. None when GitLab cannot resolve either (400)."""
        if not re.fullmatch(r"[0-9a-fA-F]{7,40}", commit):   # merge_base takes a branch too: only a sha is a commit
            raise ForgeUnreadable(f"{slug}: {commit!r} is not a commit sha")
        g = self._project_for(slug)
        q = urlencode([("refs[]", commit), ("refs[]", sha)])
        out = g._absent(f"{g.project}/repository/merge_base?{q}", (400, 404))
        if out is None:
            return None
        base = str(g._object(out).get("id") or "")
        if not re.fullmatch(r"[0-9a-f]{40}", base):
            raise ForgeUnreadable(f"{slug}: merge_base gave no commit ({base[:60]!r})")
        return base.startswith(commit.lower())

    # Read from gitlab-org/gitlab-test with glab 1.123.0, 2026-12-26: a merged MR is listed for its head and
    # for its earlier commits; a sha GitLab does not know answers 404 (*404 Commit Not Found*).
    def prs_with_commit(self, sha: str) -> list[dict] | None:
        """The MRs, in any state, that hold commit ``sha`` in the project here, as GitHub's. ``base_repo`` is
        None: GitLab lists only the MRs into this project."""
        out = self._absent(f"{self.project}/repository/commits/{sha}/merge_requests?per_page=100")
        if out is None:
            return None
        return [{**{k: r[k] for k in ("number", "ref", "state", "base", "head_sha")}, "base_repo": None}
                for r in map(self.record, _objects(out, self.cli))]

    def open_prs_files(self, limit: int = 100) -> list[dict]:
        """Open MRs of this project, each ``{number, head, files, files_cut, body, author, cross_repo}`` (the gate sweep's
        idempotency), as GitHub's: a call for the list and one per MR for its files."""
        q = urlencode({"state": "opened", "per_page": min(int(limit), 100)})
        out = []
        for m in (self._get(f"{self.project}/merge_requests?{q}") or [])[:limit]:
            diffs = self._get(f"{self.project}/merge_requests/{int(m['iid'])}/diffs?per_page=100", paginate=True)
            out.append({"number": m.get("iid"), "head": m.get("source_branch"),
                        "files": [d.get("new_path") for d in diffs or []], "files_cut": None, "body": m.get("description"),
                        "author": (m.get("author") or {}).get("username"),
                        "cross_repo": m.get("source_project_id") != m.get("target_project_id")})
        return out

    def pr_diff(self, n: int) -> str:
        """MR ``!n``'s changes as one unified diff: each file's ``---``/``+++`` lines and its hunks. A file
        GitLab leaves out (``too_large`` or ``collapsed``, its ``diff`` empty) makes it unreadable, never
        a diff that silently lacks a line the gate sweep looks for."""
        diffs = self._get(f"{self.project}/merge_requests/{int(n)}/diffs?per_page=100", paginate=True)
        cut = [d.get("new_path") for d in diffs or [] if not d.get("diff") and (d.get("too_large") or d.get("collapsed"))]
        if cut:
            raise ForgeUnreadable(f"!{int(n)}: GitLab left out the diff of {', '.join(map(str, cut))} (too large)")
        return "".join(f"--- a/{d.get('old_path')}\n+++ b/{d.get('new_path')}\n{d.get('diff') or ''}"
                       + ("" if str(d.get("diff") or "").endswith("\n") else "\n") for d in diffs or [])

    def create_pr(self, head: str, base: str, title: str, body: str) -> str:
        """Open an MR from the pushed ``head`` onto ``base``; its URL (``web_url``). Not yet run against a
        real project (TD-228: the shape is GitLab's documented create, its answer the MR object read)."""
        out = self._run(self._api(f"{self.project}/merge_requests", "-X", "POST",
                                  "-f", f"source_branch={head}", "-f", f"target_branch={base}",
                                  "-f", f"title={title}", "-f", f"description={body}"), env=_QUIET_GLAB)
        url = self._object(out).get("web_url")
        if not url:
            raise ForgeUnreadable("glab gave no web_url for the new MR")
        return str(url)

    def prs_for_branch(self, branch: str, limit: int = 5) -> list[dict]:
        q = urlencode({"source_branch": branch, "state": "all", "order_by": "created_at",
                       "sort": "desc", "per_page": limit})
        return [self.record(m) for m in self._get(f"{self.project}/merge_requests?{q}")]

    def prs_naming(self, text: str, limit: int = 50) -> list[dict]:
        """MRs in any state whose title or description the search matches `text` (a superset:
        the caller filters)."""
        q = urlencode({"search": text, "in": "title,description", "state": "all",
                       "order_by": "created_at", "sort": "desc", "per_page": limit})
        return [self.record(m) for m in self._get(f"{self.project}/merge_requests?{q}")]

    def merged_since(self, when: str, limit: int) -> list[dict]:
        """The MRs merged at or after `when`. The API filters on updated_after (a merge updates
        the MR, so nothing merged in the window is missed); merged_at is filtered here."""
        q = urlencode({"state": "merged", "updated_after": when, "order_by": "updated_at",
                       "sort": "desc", "per_page": 100})
        cut = _ts(when)
        got = [self.record(m) for m in self._get(f"{self.project}/merge_requests?{q}", paginate=True)]
        return [r for r in got if cut is None or (_ts(r["merged_at"]) or cut) >= cut][:limit]

    def open_prs(self, limit: int, timeout: float) -> list[dict]:
        """Open MRs, oldest first, each with created_at, draft and its notes as {trusted, body}
        — trusted when the author is a Developer or above on the project. The notes cost a
        call per MR that has any, so they are read only while the timeout lasts; an MR past
        it keeps an empty list (no "reviewed" mark, never a wrong one)."""
        end = time.monotonic() + timeout
        q = urlencode({"state": "opened", "order_by": "created_at", "sort": "asc", "per_page": limit})
        mrs = json.loads(self._run(self._api(f"{self.project}/merge_requests?{q}"), timeout=timeout,
                                   env=_QUIET_GLAB) or "[]")
        out, members = [], None
        for m in mrs:
            rec = self.record(m)
            rec["comments"] = []
            left = end - time.monotonic()
            if m.get("user_notes_count") and left > 0.5:
                try:
                    if members is None:  # the first 100 only: anyone past them reads as untrusted
                        members = {u.get("username"): u.get("access_level") or 0 for u in json.loads(
                            self._run(self._api(f"{self.project}/members/all?per_page=100"),
                                      timeout=left, env=_QUIET_GLAB) or "[]")}
                    rec["comments"] = [
                        {"trusted": members.get(c["author"], 0) >= 30, "body": c["body"]}
                        for c in self.comments(m.get("iid"), timeout=end - time.monotonic())]
                except (ForgeUnreadable, ValueError, TypeError, AttributeError):
                    pass
            out.append(rec)
        return out

    def comments(self, n: int, timeout: float | None = None) -> list[dict]:
        """[{author, created_at, updated_at, body}] of the MR's notes, oldest first, GitLab's
        own events (system notes) left out. A token that cannot read notes gets 403 here —
        "cannot read", never "no review" (…/discussions would answer [] instead)."""
        if timeout is not None and timeout <= 0:
            raise ForgeUnreadable("out of time before the notes were read")
        try:
            raw = _pages(self._run(self._api(
                f"{self.project}/merge_requests/{int(n)}/notes?sort=asc&order_by=created_at&per_page=100",
                "--paginate"), timeout=timeout))
        except ValueError as e:
            raise ForgeUnreadable(f"{self.cli} gave unparseable JSON ({e})") from None
        return [{"author": (c.get("author") or {}).get("username"), "created_at": c.get("created_at"),
                 "updated_at": c.get("updated_at"), "body": c.get("body")}
                for c in raw if not c.get("system")]

    def commit_parents(self, sha: str) -> int:
        return len(self._get(f"{self.project}/repository/commits/{sha}").get("parent_ids") or [])

    def commit_list(self, n: int) -> list[dict]:
        """The MR's commits, oldest first, as squash_message() takes them (TD-232). GitLab lists them
        newest first and with no cap or count to compare, so `--paginate` reading every page is the
        check: a page that cannot be read raises ForgeUnreadable."""
        got = self._get(f"{self.project}/merge_requests/{int(n)}/commits?per_page=100", paginate=True)
        if not all(isinstance(c, dict) and "message" in c for c in got):
            raise ForgeUnreadable(f"{self.ref(n)}'s commits are not a list of commits")
        return [{"message": c.get("message") or "", "author_name": c.get("author_name") or "",
                 "author_email": c.get("author_email") or ""} for c in reversed(got)]

    def pr_commits(self, pr: dict) -> int | None:
        """How many commits the MR carried (TD-224): its commits list, which GitLab keeps after a
        squash merge. Asked here rather than in pr(), whose other callers never need it."""
        if pr.get("commits") is not None:
            return pr["commits"]
        n = pr.get("number")
        if n is None:
            return None
        got = self._get(f"{self.project}/merge_requests/{int(n)}/commits?per_page=100", paginate=True)
        return len(got) if isinstance(got, list) else None

    # -- CI: pipelines -------------------------------------------------------------------

    def _listed(self, endpoint: str) -> list[dict]:
        """Every page of a list of jobs; ForgeUnreadable for an answer that is no such list."""
        got = self._get(endpoint, paginate=True)
        if not all(isinstance(x, dict) and "status" in x for x in got):
            raise ForgeUnreadable(f"{self.cli} gave no list of jobs")
        return got

    def _failed_pipeline(self, pid: int, sha: str) -> dict[str, str]:
        """What a failed pipeline's run says beside its name and status (TD-470): `conclusion` "not_run" when
        nothing on it ran and failed, else "failure". It is "not_run" with `wanting` (compute minutes, a runner)
        when each failed job that may not fail never started for want of it, and without when there are no
        jobs and no yaml_errors; a trigger job or a commit status that failed makes either red. The jobs, trigger
        jobs or statuses unreadable is red too, with `unread` saying why.

        The jobs endpoint lists each job's latest try and no trigger jobs. The commit's statuses hold both kinds
        again, under the same ids (GitLab's source at 19.7: each is a CommitStatus), so the jobs' ids are left out;
        a trigger job that counts has made it red by then."""
        at = f"{self.project}/pipelines/{pid}"
        try:
            jobs = self._listed(f"{at}/jobs?per_page=100")
            failed = [j for j in jobs if j["status"] == "failed" and not j.get("allow_failure")]
            wanting = {_NEVER_STARTED.get(str(j.get("failure_reason"))) if j.get("started_at", "") is None else None
                       for j in failed}
            if None in wanting or (jobs and not failed):
                return {"conclusion": "failure"}
            # deprecated since 19.2 for /trigger_jobs, which an older GitLab does not have
            triggers = self._listed(f"{at}/bridges?per_page=100")
            own = {j.get("id") for j in jobs}
            if (any(t["status"] == "failed" and not t.get("allow_failure") for t in triggers)
                    or any(st["conclusion"] == "failure" and st["pipeline_id"] == pid and st["id"] not in own
                           for st in self.statuses(sha))):
                return {"conclusion": "failure"}
        except ForgeUnreadable as e:
            return {"conclusion": "failure", "unread": str(e)}
        if jobs:
            return {"conclusion": "not_run", "wanting": " and ".join(sorted(filter(None, wanting), reverse=True))}
        try:
            whole = self._get(at)
        except ForgeUnreadable:
            whole = None
        return {"conclusion": "failure" if isinstance(whole, dict) and whole.get("yaml_errors") else "not_run"}

    def check_runs(self, sha: str) -> list[dict]:
        """[{name, status, conclusion}], one per pipeline on sha (the push's and the MR's).
        A failed pipeline that never ran has the conclusion "not_run", which the ci row names as
        no evidence, never as a red build: one with no jobs (a new gitlab.com account's runner
        verification read this way, 2026-10-13), or one whose failed jobs never started for want
        of compute minutes or a runner, which its `wanting` names (TD-470). A broken .gitlab-ci.yml
        also fails with no jobs, so the pipeline's own yaml_errors is read: set, it stays red."""
        out, external = [], {}
        for p in self._get(f"{self.project}/pipelines?sha={sha}&per_page=100"):
            if p.get("source") == "external":
                # opened by a commit status posted from outside CI (precheck's cadence/precheck,
                # TD-118) and holding only such statuses: read as them, by name, never as an
                # anonymous pipeline beside them
                external[p.get("id")] = p
                continue
            status, conclusion = _PIPELINE.get(p.get("status"), (p.get("status"), None))
            out.append({"name": f"pipeline {p.get('id')} ({p.get('source')})", "status": status, "conclusion": conclusion,
                        **(self._failed_pipeline(p["id"], sha) if p.get("status") == "failed" else {})})
        if external:
            held = [st for st in self.statuses(sha) if st.get("pipeline_id") in external]
            out += held
            # one whose statuses did not come back (a race, a page past the first) is kept as a
            # pipeline: its verdict is never dropped
            for pid, p in external.items():
                if not any(st.get("pipeline_id") == pid for st in held):
                    status, conclusion = _PIPELINE.get(p.get("status"), (p.get("status"), None))
                    out.append({"name": f"pipeline {pid} (external)", "status": status,
                                "conclusion": conclusion})
        return out

    @staticmethod
    def head_ref(n: int) -> str:
        return f"refs/merge-requests/{int(n)}/head"

    def statuses(self, sha: str, name: str | None = None) -> list[dict]:
        """[{id, name, status, conclusion, kind, pipeline_id}] — the latest commit status per name on
        sha (GitLab's default; `all=true` would list each post), only `name`'s when given, in
        check-run shape (TD-118). Read on the probe project, 2026-10-15: a status posted to a
        commit with no pipeline opens one of `source: external` holding it; posted to a commit
        whose ref already has a pipeline, it joins that pipeline (whose status then follows it)
        and is listed by neither pipeline's jobs. The list holds a pipeline's own jobs and trigger
        jobs too, under their own ids (TD-470)."""
        q = f"&name={quote(name, safe='')}" if name else ""
        out = []
        for st in self._get(f"{self.project}/repository/commits/{sha}/statuses?per_page=100{q}", paginate=True):
            status, conclusion = _STATUS.get(st.get("status"), ("in_progress", None))
            if conclusion == "failure" and st.get("allow_failure"):
                conclusion = "neutral"
            out.append({"id": st.get("id"), "name": st.get("name"), "kind": "status", "status": status,
                        "conclusion": conclusion, "description": st.get("description"),
                        "pipeline_id": st.get("pipeline_id")})
        return out

    def named_status(self, sha: str, name: str) -> list[dict]:
        """The latest status called `name` on sha — one check_runs misses when it joined a CI
        pipeline rather than opening an external one (TD-118)."""
        return self.statuses(sha, name)

    def set_status(self, sha: str, ok: bool, context: str, description: str, target_url: str | None = None) -> None:
        """Record a commit status on sha (TD-118): `failed` is GitLab's word for failure (any
        other state is a 400), and the description is capped at 255 characters (a longer
        one is refused, read 2026-10-15). `target_url` is where the status links to (TD-303)."""
        self._run(self._api(f"{self.project}/statuses/{sha}", "-X", "POST",
                            "-f", f"state={'success' if ok else 'failed'}", "-f", f"name={context}",
                            "-f", f"description={fit(description, self.STATUS_LIMIT)}",
                            *(["-f", f"target_url={target_url}"] if target_url else [])), env=_QUIET_GLAB)

    def post_pr_comment(self, n: int, body: str) -> str:
        """Post ``body`` as a note on MR ``n``; its URL (TD-303). Not yet run against a real project: GitLab's
        documented create, whose answer carries the note's id and no URL, so the URL is made from it."""
        note = self._object(self._run(self._api(f"{self.project}/merge_requests/{int(n)}/notes", "-X", "POST",
                                                "-f", f"body={body}"), env=_QUIET_GLAB)).get("id")
        if not note:
            raise ForgeUnreadable("glab gave no id for the new note")
        return f"https://{self.host}/{self.path}/-/merge_requests/{int(n)}#note_{note}"

    def post_commit_comment(self, sha: str, body: str) -> str:
        """Post ``body`` on the commit ``sha``; its URL (TD-303). As a discussion, because a plain commit
        comment's answer carries no id. Not yet run against a real project, as post_pr_comment()."""
        d = self._object(self._run(self._api(f"{self.project}/repository/commits/{sha}/discussions", "-X", "POST",
                                             "-f", f"body={body}"), env=_QUIET_GLAB))
        notes = d.get("notes")
        note = notes[0].get("id") if isinstance(notes, list) and notes and isinstance(notes[0], dict) else None
        if not note:
            raise ForgeUnreadable("glab gave no id for the new commit note")
        return f"https://{self.host}/{self.path}/-/commit/{sha}#note_{note}"

    @staticmethod
    def ci_runs_registered(sha: str) -> list[dict]:
        """GitLab creates the pipeline with the push (both were there when the MR was read), so
        there is no registered-but-not-listed run to wait for: check_runs lists it, pending."""
        return []

    @staticmethod
    def ci_active_workflows() -> int:
        return 0

    # -- settings ----------------------------------------------------------------------------

    def _project_for(self, slug: str) -> "GitLab":
        return self if slug.lower() == f"{self.host}/{self.path}".lower() else GitLab(
            slug=slug, cwd=self.cwd, spent=self.spent, per_call=self.per_call, total=self.total)

    def repo_settings(self, slug: str) -> tuple[int, str, str]:
        """(rc, the project's JSON, stderr). A key the JSON lacks is one this token cannot see."""
        g = self._project_for(slug)
        return g.call(g._api(g.project))

    def settings_lines(self, slug: str) -> str:
        rc, out, err = self.repo_settings(slug)
        if rc != 0:
            msg = (err or out).strip()
            raise ForgeUnreadable(msg.splitlines()[-1] if msg else f"{self.cli} failed")
        try:
            got = json.loads(out)
        except ValueError as e:
            raise ForgeUnreadable(f"{self.cli} gave unparseable JSON ({e})") from None
        # null is "this token cannot see it" (adopt_repo_settings.sh's word); a key that is
        # there but null (the squash template, until set) is "unset": drift, not unreadable
        return "".join(f"{k}={'null' if k not in got else 'unset' if got[k] is None else show(got[k])}\n"
                       for k in self.settings_wanted)

    def patch_settings(self, slug: str, pairs: list[str]) -> None:
        g = self._project_for(slug)
        args = g._api(g.project, "-X", "PUT")
        for p in pairs:
            k, _, v = p.partition("=")
            v = unshow(v)
            args += ["-F", f"{k}={str(v).lower()}"] if isinstance(v, bool) else ["-f", f"{k}={v}"]
        rc, out, err = g.call(args)
        if rc != 0:
            raise ForgeUnreadable(g._said(rc, out, err))

    # -- a branch that is behind (cadence.md §4.7, TD-469) --------------------------------------
    # Tried on a project of ours on gitlab.com, 2026-12-28: under ff a merge request behind its target is refused
    # (need_rebase); with this on it merges, and squash_commit_sha is the commit on the target.

    @staticmethod
    def merge_scans(repo: dict) -> list[Scan]:
        """Not one of settings_wanted: a GitLab before 19.4 leaves the key out, which must not make the rest
        unreadable. The attention report's settings line and auto_rebase() both read this one copy."""
        if AUTO_REBASE not in repo:
            return [Scan(AUTO_REBASE, "not-checked", "not shown (GitLab before 19.4, or this token cannot see it): look for "
                                                     "*Enable automatic rebase prior to merge* in Settings, Merge requests")]
        if not isinstance(repo[AUTO_REBASE], bool):
            return [Scan(AUTO_REBASE, "unreadable", f"GitLab gives it as {show(repo[AUTO_REBASE])}, neither on nor off")]
        if repo[AUTO_REBASE]:
            return [Scan(AUTO_REBASE, "ok", "on")]
        return [Scan(AUTO_REBASE, "drift", "off (cadence: on, or a branch that is behind cannot merge)")]

    def auto_rebase(self, slug: str) -> list[Scan]:
        g = self._project_for(slug)
        try:
            return self.merge_scans(g._asked(g.project))
        except ForgeUnreadable as e:
            return [Scan(AUTO_REBASE, "unreadable", str(e))]

    def set_auto_rebase(self, slug: str) -> tuple[str, str]:
        g = self._project_for(slug)
        try:
            held = g._asked(g.project)
            row = self.merge_scans(held)[0]
            if row.state == "ok":
                return "", ""
            if row.state != "drift":
                return "skipped", f"reads {row.state}, so it is not written: {row.read}"
            if held.get("merge_method") != "ff":
                return "skipped", (f"not tried, since merge_method is {show(held.get('merge_method'))} and not ff: "
                                   "GitLab applies it only to a method that rebases")
        except ForgeUnreadable as e:
            return "refused", str(e)
        rc, out, err = g.call(g._api(g.project, "-X", "PUT", "-F", f"{AUTO_REBASE}=true"), env=_QUIET_GLAB)
        return ("refused", g._said(rc, out, err)) if rc else ("applied", "")

    # -- the forge's own scanning (cadence.md §4.7, TD-372; read from gitlab.com with glab 1.123.0,
    # 2026-12-23 and 2026-12-24) ----------------------------------------------------------------

    def _said(self, rc: int, out: str, err: str) -> str:
        """glab prints only "glab: HTTP 403" for some refusals; GitLab's own words are on stdout."""
        try:
            body = json.loads(out)
        except ValueError:
            body = None
        why = None
        if isinstance(body, dict):
            why = body.get("error_description") or body.get("message") or body.get("error") or body.get("errors")
        said = " ".join((err or ("" if why else out)).split())
        if why and str(why) not in said:
            said = f"{said} ({why})" if said else str(why)
        return " ".join(said.split()) or f"{self.cli} failed ({rc})"

    def _asked(self, endpoint: str, *extra: str) -> dict:
        """One call's JSON object; ForgeUnreadable in GitLab's own words when it is refused."""
        rc, out, err = self.call(self._api(endpoint, *extra), env=_QUIET_GLAB)
        if rc != 0:
            raise ForgeUnreadable(self._said(rc, out, err))
        return self._object(out)

    def _ultimate(self) -> bool:
        """Whether the project has Ultimate's features. The push protection flag cannot say: gitlab.com saves
        it on a Free project too, and refuses no push there."""
        got = self._asked("graphql", "-f", f"query={_SCANNERS}", "-f", f"path={self.path}")
        if got.get("errors"):
            raise ForgeUnreadable(self._said(0, json.dumps(got), ""))
        data = got.get("data")
        project = data.get("project") if isinstance(data, dict) else None
        if not isinstance(project, dict):
            raise ForgeUnreadable("GitLab shows no such project to this token")
        held = project.get("securityScanners")
        names = held.get("available") if isinstance(held, dict) else None
        if not isinstance(names, list):
            raise ForgeUnreadable("GitLab gave no list of the scanners the project can use")
        return "DEPENDENCY_SCANNING" in names

    def _push_protection(self) -> Scan:
        name = "secret_push_protection"
        try:
            if not self._ultimate():
                return Scan(name, "n/a", _NEEDS_ULTIMATE)
            on = self._asked(f"{self.project}/security_settings").get("secret_push_protection_enabled")
        except ForgeUnreadable as e:
            return Scan(name, "unreadable", str(e))
        if not isinstance(on, bool):
            return Scan(name, "unreadable", "GitLab's security settings hold no secret_push_protection_enabled")
        return Scan(name, "ok", "on") if on else Scan(name, "drift", "off (cadence: on with GitLab Ultimate)")

    def _pipeline_jobs(self) -> list[str] | None:
        """The names of the jobs in the pipeline GitLab works out, however each was included; None where
        there is no pipeline file and Auto DevOps chooses them."""
        got = self._asked(f"{self.project}/ci/lint?include_jobs=true")
        jobs, errors = got.get("jobs"), got.get("errors")
        if got.get("valid") is False and errors == ["Please provide content of .gitlab-ci.yml"]:
            return None if self._asked(self.project).get("auto_devops_enabled") is True else []
        if got.get("valid") is not True:
            why = "; ".join(map(str, errors)) if isinstance(errors, list) and errors else "it did not say why"
            raise ForgeUnreadable(f"GitLab calls the pipeline invalid: {' '.join(why.split())}")
        if not isinstance(jobs, list):
            raise ForgeUnreadable("GitLab gave no list of the pipeline's jobs")
        return [str(j.get("name")) for j in jobs if isinstance(j, dict)]

    def scanning(self, slug: str) -> list[Scan]:
        g = self._project_for(slug)
        push = g._push_protection()
        jobs: list[str] | None = []
        failed = ""
        try:
            jobs = g._pipeline_jobs()
        except ForgeUnreadable as e:
            failed = str(e)

        def job(name: str, found: bool, needless: str, cure: str) -> Scan:
            if failed:
                return Scan(name, "unreadable", failed)
            if found:
                return Scan(name, "ok", "in the pipeline")
            if needless:
                return Scan(name, "n/a", needless)
            if push.state == "unreadable":
                return Scan(name, "unreadable", "no such job, and whether one is needed waits on the row above")
            if jobs is None:
                return Scan(name, "not-checked", "Auto DevOps chooses the jobs")
            return Scan(name, "drift", "no such job in the pipeline", cure)

        names = jobs or []
        secrets = job("secret_detection", "secret_detection" in names,
                      "push protection refuses the push" if push.state == "ok" else "", _SECRET_CURE)
        if push.state == "n/a":
            return [push, secrets, Scan("dependency_scanning", "n/a", _NEEDS_ULTIMATE)]
        return [push, secrets, job(
            "dependency_scanning",
            any(n == "dependency-scanning" or n.endswith("-dependency_scanning") for n in names), "", _DEPENDENCY_CURE)]

    def _write_scans(self, slug: str, names: list[str]) -> dict[str, str | None]:
        g = self._project_for(slug)   # names: push protection alone, the one row that drifts with no cure
        rc, out, err = g.call(g._api(f"{g.project}/security_settings", "-X", "PUT",
                                     "-F", "secret_push_protection_enabled=true"), env=_QUIET_GLAB)
        return dict.fromkeys(names, g._said(rc, out, err) if rc else None)

    # -- the forge holding the merge gate (cadence.md §4.7, TD-427) -----------------------------
    # GitLab's *Pipelines must succeed* names no status. Tried on a project of ours, 2026-12-26: with no pipeline of
    # its own, where the precheck's status opens an external one, a merge request with no status and one whose status
    # failed were refused, and one whose status passed merged. With a pipeline of its own that pipeline alone may
    # satisfy the setting, and none could be run there to try it: that kind is not checked. Another tool that posts statuses
    # to a project with no pipeline file would open the external pipeline too: no read tells that, so the row says it.

    gate_refuses = (f"{GATE}: GitLab will refuse to merge a merge request into any branch until its pipeline has "
                    f"succeeded, which here is the one {PRECHECK} opens. That includes the merge requests of any tool that does "
                    "not write the status before it merges.")
    GATE_SETTINGS = MappingProxyType({"only_allow_merge_if_pipeline_succeeds": True, "allow_merge_on_skipped_pipeline": False})

    def _gate(self, slug: str) -> Scan:
        g = self._project_for(slug)
        if g._pipeline_jobs() != []:
            return Scan(GATE, "not-checked", f"this project has a pipeline of its own, and GitLab's *Pipelines must succeed* "
                                             f"asks for that one: it does not require {PRECHECK}")
        held = g._asked(g.project)
        unseen = [k for k in self.GATE_SETTINGS if k not in held]
        if unseen:
            raise ForgeUnreadable(f"GitLab does not show {' or '.join(unseen)} to this token")
        # null is GitLab's own unset, which is off
        off = [f"{k} is {show(held[k])}" for k, want in self.GATE_SETTINGS.items() if (held[k] is True) is not want]
        if off:
            return Scan(GATE, "drift", f"{', '.join(off)} (cadence: a merge needs a pipeline that succeeded)")
        return Scan(GATE, "ok", f"a merge needs a pipeline that succeeded, and {PRECHECK} opens it (another tool's status would too)")

    def _write_gate(self, slug: str) -> str | None:
        g = self._project_for(slug)
        rc, out, err = g.call(g._api(g.project, "-X", "PUT", *(x for k, v in self.GATE_SETTINGS.items()
                                                              for x in ("-F", f"{k}={show(v)}"))), env=_QUIET_GLAB)
        return g._said(rc, out, err) if rc else None

    # -- the remote tier (TD-110; read off gitlab.com with glab 1.123.0, 2026-10-14) ------------
    # Each returns (rc, out, err) as GitHub's do. Repos are `group/sub/repo` on this backend's
    # host; the tier puts the host in front.

    def _call_json(self, endpoint: str, *flags: str, read: Callable[[str], object] = json.loads) -> tuple[int, object, str]:
        rc, out, err = self.call(self._api(endpoint, *flags))
        if rc != 0:
            # the error's own line alone: glab may print a notice before it, and the remote tier shows what this gives
            return rc, None, self._said(rc, out, (err.strip().splitlines() or [""])[-1])
        try:
            return 0, read(out), ""
        except ValueError as e:
            return 1, None, f"{self.cli} gave unparseable JSON ({e})"

    def _call_list(self, endpoint: str) -> tuple[int, list, str]:
        """Every page of a listing as one list; [] beside an rc that is not 0."""
        rc, got, err = self._call_json(endpoint, "--paginate", read=_pages)
        if isinstance(got, list):
            return rc, got, err
        return rc or 1, [], err or f"{self.cli} gave no list"

    def whoami(self) -> tuple[int, str, str]:
        rc, got, err = self._call_json("user")
        if rc != 0:
            return rc, "", err
        if not (isinstance(got, dict) and got.get("username")):
            return 1, "", f"{self.cli} could not name the user"
        return 0, got["username"], err

    def owners(self) -> tuple[int, str, str]:
        """The groups the user is a member of, one full_path a line, a subgroup left out when
        its parent is listed (the parent's listing includes it). A fine-grained token without
        Group: Read answers 403 here, read 2026-10-14: the caller says so."""
        rc, got, err = self._call_list("groups?min_access_level=10&per_page=100")
        if rc != 0:
            return rc, "", err
        paths = [g["full_path"] for g in got if isinstance(g, dict) and g.get("full_path")]
        return 0, "\n".join(p for p in paths
                            if not any(p.startswith(q + "/") for q in paths)), ""

    def list_repos(self, owner: str, limit: int) -> tuple[int, str, str]:
        """JSON [{name, archived}] on rc 0. A group's projects with its subgroups'; a name that
        is no group (404) is read as a user's namespace."""
        q = "per_page=100"
        rc, got, err = self._call_list(f"groups/{quote(owner, safe='')}/projects?include_subgroups=true&{q}")
        if rc > 0 and "(HTTP 404)" in err:
            rc, got, err = self._call_list(f"users/{quote(owner, safe='')}/projects?{q}")
        if rc != 0:
            return rc, "", err
        try:
            return 0, json.dumps([{"name": p["path_with_namespace"], "archived": bool(p.get("archived"))}
                                  for p in got][:limit]), ""
        except (KeyError, TypeError):
            return 0, "not a project list", ""   # the caller reports it unparseable

    def read_file(self, repo: str, path: str) -> tuple[int, str, str]:
        """The file's text on rc 0; rc NOT_FOUND when the project has no such file, or no
        commit at all (an empty project: "404 Commit Not Found"). A missing project — or one
        this token cannot see, which GitLab answers the same — is an error, not NOT_FOUND."""
        rc, out, err = self.call(self._api(f"projects/{quote(repo, safe='')}/repository/files/"
                                           f"{quote(path, safe='')}/raw?ref=HEAD"))
        if rc > 0 and "(HTTP 404)" in err and "Project Not Found" not in err:
            return NOT_FOUND, out, err
        return rc, out, err

    def list_dir(self, repo: str, path: str) -> tuple[int, list[str], str]:
        """The names in the directory ``path`` on the default branch, sorted, a directory's ending in ``/``
        (TD-266: a v3 board is a directory), from the repository tree API, every page. rc NOT_FOUND when the
        project has no such directory ("404 Tree Not Found", or an empty listing) or no commit; a missing project is an error, as
        in ``read_file``."""
        rc, got, err = self._call_list(f"projects/{quote(repo, safe='')}/repository/tree"
                                       f"?path={quote(path, safe='')}&ref=HEAD&per_page=100")
        if rc > 0 and "(HTTP 404)" in err and "Project Not Found" not in err:
            return NOT_FOUND, [], err
        if rc != 0:
            return rc, [], err
        if not got:   # git keeps no empty tree: an empty answer (an older GitLab's for a missing path) is none
            return NOT_FOUND, [], f"{path}: no such directory"
        return 0, _names(got, "tree"), ""


# GitLab's notes call runs from the SessionStart hook too: glab must never prompt there.
_QUIET_GLAB = {"NO_PROMPT": "true"}


def nothing_left(root: "Path | str", base: str | None, head_sha: str | None,
                 timeout: float = 5.0) -> bool | None:
    """True when a PR has nothing left to merge: every file its head changed since its
    merge-base with origin/<base> is already the same on origin/<base> — its changes landed by
    another PR (one stacked on it and squash-merged first: shiftlead#1728, TD-114). False when
    one still differs. None when git here cannot tell: the head commit not fetched (a fork's),
    no origin/<base>, a git error or the timeout. Local git only — no forge call; a stale
    origin/<base> mostly reads a superseded PR as False, but a file the base changed back since
    the last fetch can read a live one as True — fetch first (the sweep does)."""
    if not base or not head_sha or base.startswith("-") or not re.fullmatch(r"[0-9a-fA-F]{7,64}", head_sha):
        return None
    end = time.monotonic() + timeout

    def git(*args: str) -> str | None:
        left = end - time.monotonic()
        if left <= 0:
            return None
        try:
            r = subprocess.run(["git", "-C", str(root), *args], check=False, capture_output=True,
                               text=True, timeout=left)
        except (OSError, subprocess.SubprocessError):
            return None
        return r.stdout if r.returncode == 0 else None

    ref = f"refs/remotes/origin/{base}"
    mb = git("merge-base", ref, head_sha)
    if not mb:
        return None
    mine = git("diff", "--no-renames", "--name-only", "-z", mb.strip(), head_sha)
    differ = git("diff", "--no-renames", "--name-only", "-z", ref, head_sha)
    if mine is None or differ is None:
        return None
    return not ({f for f in mine.split("\0") if f} & {f for f in differ.split("\0") if f})


def merged_pr(f: "GitHub | GitLab", sha: str, into: str) -> tuple[bool, str]:
    """Did commit ``sha`` land by a PR merged into branch ``into`` of the repo here (TD-424)? (True, the PR) when it
    is the head of one, or an ancestor of its head; (False, what was found instead) otherwise. It asks about the
    commit, never a branch's name: one made after the merge is in no merged PR. A merge reverted since still counts:
    the PR keeps the commits. Where origin still has a renamed repo's old name, its PRs read as another repo's, and
    the answer is no. A forge that cannot be read raises
    ForgeUnreadable, which is never a no."""
    prs = f.prs_with_commit(sha)
    if prs is None:
        return False, "the forge does not know its last commit"
    here = (f.slug or "").lower()
    landed, other = [], []
    for p in prs:
        elsewhere = p["base_repo"] and here and p["base_repo"].lower() != here
        if p["state"] == "merged" and p["base"] == into and not elsewhere:
            landed.append(p)
        elif p["state"] == "merged":
            other.append(f"{p['ref']} merged into {p['base_repo'] + ':' if elsewhere else ''}{p['base']}")
        else:
            other.append(f"{p['ref']} is {p['state']}")
    for p in sorted(landed, key=lambda p: p["head_sha"] != sha):   # its own head first: no second call
        # the list is the forge's word that the PR held the commit; a head pushed over it since is not
        if p["head_sha"] == sha or (p["head_sha"] and f.includes(f.slug or "{owner}/{repo}", p["head_sha"], sha)):
            return True, f"{p['ref']}, merged into {into}"
        other.append(f"{p['ref']} merged without it")
    return False, f"no pull request merged into {into} holds its last commit" + (f" ({', '.join(other)})" if other else "")


def unseen_push(root: "Path | str", branch: str | None, head_sha: str | None,
                timeout: float = 5.0) -> str | None:
    """TD-186: this checkout's tip (full sha) when it has a PR's head ``branch`` checked out and
    holds a commit the forge's ``head_sha`` lacks — a push the PR API has not caught up on yet, or
    one never pushed. None when another branch (or none) is checked out, the tip is ``head_sha``
    or behind it (someone else pushed), ``head_sha`` is not here, or git cannot tell. Local git
    only, no fetch: a session runs its gate from the worktree it pushed from."""
    if not branch or not head_sha or not re.fullmatch(r"[0-9a-fA-F]{7,64}", head_sha):
        return None

    def git(*args: str) -> subprocess.CompletedProcess | None:
        try:
            return subprocess.run(["git", "-C", str(root), *args], check=False, capture_output=True,
                                  text=True, timeout=timeout)
        except (OSError, subprocess.SubprocessError):
            return None

    on = git("symbolic-ref", "-q", "--short", "HEAD")
    tip = git("rev-parse", "-q", "--verify", "HEAD^{commit}")
    if not on or on.returncode != 0 or on.stdout.strip() != branch or not tip or tip.returncode != 0:
        return None
    tip_sha = tip.stdout.strip()
    if tip_sha.lower().startswith(head_sha.lower()):
        return None
    anc = git("merge-base", "--is-ancestor", tip_sha, head_sha)
    # 0: the tip is in the head's history (the forge has more); 1: it is not; else head_sha is unknown here
    return tip_sha if anc is not None and anc.returncode == 1 else None


HEAD_WAIT = 30.0   # TD-186: seconds to wait for the forge to see a push (PRECHECK_HEAD_WAIT)


def expected_head(root: "Path | str", spec: str) -> str:
    """The sha an `--expect SPEC` names: the full one when SPEC is a commit in this clone, else SPEC
    itself, lower case, when it reads as a sha of 7 or more digits. ValueError, with the words to
    print, for anything else. precheck.py and check_cadence.py both read their flag here."""
    if spec.startswith("-"):
        raise ValueError(f"--expect {spec!r} is no sha")
    try:
        r = subprocess.run(["git", "-C", str(root), "rev-parse", "--verify", "-q", f"{spec}^{{commit}}"],
                           check=False, capture_output=True, text=True, timeout=30)
        full = r.stdout.strip() if r.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        full = ""   # git cannot say: a sha still reads as one below, and a name is refused
    sha = full or spec.lower()
    if not re.fullmatch(r"[0-9a-f]{7,64}", sha):
        raise ValueError(f"--expect {spec!r} is no commit here and no sha")
    return sha


def head_is(sha: str, expect: str) -> bool:
    """Whether a PR's head `sha` is the commit `expected_head()` gave (a full sha, or the start of one)."""
    return sha.lower().startswith(expect)


def head_wait() -> float:
    """Seconds to re-read a PR while its head lags a push: PRECHECK_HEAD_WAIT, 0-600, else HEAD_WAIT.
    ValueError, with the words to print, when it is no such number."""
    raw = os.environ.get("PRECHECK_HEAD_WAIT")
    try:
        wait = HEAD_WAIT if raw is None else float(raw)
    except ValueError:
        wait = float("nan")
    if not 0 <= wait <= 600:   # nan and inf fail it too
        raise ValueError(f"PRECHECK_HEAD_WAIT={raw!r} is no number of seconds from 0 to 600")
    return wait


def head_pause(wait: float) -> float:
    """Seconds between two reads of a PR while waiting up to `wait` for its head."""
    return max(0.05, min(3.0, wait / 10))


def head_lag(root: "Path | str", pr: dict, timeout: float = 10.0) -> tuple[str, str] | None:
    """TD-186: (where, sha) when the head the forge's PR API names is not its branch's newest
    commit — the API lags a push by seconds. ``where`` is origin's branch when ``git ls-remote``
    reads it at another commit (git sees a push at once, from any checkout), else this checkout's
    branch when ``unseen_push`` finds a commit the head lacks. None for a fork's PR (its branch is
    neither origin's nor this checkout's), a branch origin does not hold, or when git cannot tell."""
    head, sha = pr.get("head"), pr.get("head_sha") or ""
    if pr.get("cross_repo") or not head or head.startswith("-") \
            or not re.fullmatch(r"[0-9a-fA-F]{7,64}", sha):
        return None
    try:
        r = subprocess.run(["git", "-C", str(root), "ls-remote", "origin", f"refs/heads/{head}"],
                           check=False, capture_output=True, text=True, timeout=timeout)
        tip = (r.stdout.split() or [""])[0] if r.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        tip = ""
    if re.fullmatch(r"[0-9a-f]{40,64}", tip) and not tip.startswith(sha.lower()):
        return f"origin's {head}", tip
    local = unseen_push(root, head, sha)
    return (f"this checkout's {head}", local) if local else None


PR_SEARCH_LIMIT = 100   # in_flight's page per search; a full one reads as "cannot see all"


class _Flight:
    """One look at whether an entry is being worked: the three lookups, and what they found or could not see."""

    def __init__(self, root: Path, timeout: float) -> None:
        import nudge_user_attention as N  # sibling SYNC script: the default-branch rule (§9)
        self.root, self.timeout = root, timeout
        self.base = N.default_branch(root)
        self.found, self.blind = 0, False
        self.filer: str | None = None
        self.stale = ""
        if self.git("fetch", "--quiet", "origin", self.base) is None:
            self.stale, self.blind = " (not fetched: as last fetched)", True

    def git(self, *args: str) -> str | None:
        try:
            r = subprocess.run(["git", "-C", str(self.root), *args], check=False, capture_output=True,
                               text=True, timeout=self.timeout, env={**os.environ, "GIT_TERMINAL_PROMPT": "0"})
        except (OSError, subprocess.SubprocessError):
            return None
        return r.stdout if r.returncode == 0 else None

    def unseen(self, line: str) -> str:
        """`line`, of a lookup that could not be made: a "cannot see" is never "none"."""
        self.blind = True
        return line

    def read_ledger(self, typed: str) -> str:
        """Read the ledger at origin/<base>, and by it the entry's id as `typed`; why that is no id of its, or ""."""
        import entry_id as I  # sibling SYNC script: the form of an entry's id (TD-358)
        import ledger as L  # sibling SYNC script: the ledger in either layout, read at a ref (TD-160)
        at_base, ref = f"origin/{self.base}", f"refs/remotes/origin/{self.base}"
        self.n = I.number(typed)
        self.io = io = L.git_io(self.root, ref, "docs")
        self.rel = L.ledger_at(self.root, io) if io else L.LEDGER_REL
        self.unread = L.why_lost(self.rel, None, io, at_base) if io else \
            f"git cannot list docs/ at {at_base}" if L.has_ref(self.root, ref) else ""
        self.text, self.arch = L.read_pair(self.rel, None, io) if io and not self.unread else (None, "")
        self.listed = I.names(self.text) if self.text is not None else tuple(dict.fromkeys((I.prefix(typed), I.TD)))
        if why := I.unlisted(typed, self.listed):
            return why
        self.held = I.spelled(self.text, self.arch)
        self.tid = self.held.get(self.n) or I.spell(self.n, I.prefix(typed))
        self.names = I.named_in(self.n, self.listed)   # `<repo>#TD-NNN` is another repo's (§2.2)
        return ""

    def list_branches(self) -> None:
        heads = self.git("ls-remote", "--heads", "origin")   # origin's branches, asked live
        self.live = None if heads is None else [ln.split("\t", 1)[-1].removeprefix("refs/heads/") for ln in heads.splitlines()]

    def on_branch(self, ref: str) -> bool | None:
        """Whether a branch's name names the entry; None when it may, and its tree could not be read. A prefix that is not
        TD counts only where the default branch's ledger or the branch's own holds the entry so spelled (cadence.md §2.2)."""
        import entry_id as I
        as_td, others = I.on_branch(ref, self.n, self.listed)
        if as_td or (others and self.n in self.held):
            return as_td or I.prefix(self.held[self.n]) in others
        if not others or ref not in (self.live or []):
            return False
        theirs = self._spelled_on(ref)
        return None if theirs is None else self.n in theirs and I.prefix(theirs[self.n]) in others

    def _spelled_on(self, ref: str) -> dict[int, str] | None:
        """The ids a branch's own ledger holds, by number; None when its tree was not fetched or its ledger not read."""
        import entry_id as I
        import ledger as L
        at = f"refs/cadence/in-flight/{ref}"
        if self.git("fetch", "--quiet", "--no-tags", "origin", f"+refs/heads/{ref}:{at}") is None:
            return None
        try:
            bio = L.git_io(self.root, at, "docs")
            bledger = L.ledger_at(self.root, bio) if bio else ""
            if bio is None or L.lost_files(bledger, None, bio):
                return None
            return I.spelled(*L.read_pair(bledger, None, bio))
        finally:
            self.git("update-ref", "-d", at)

    def status_line(self) -> str:
        """The entry's Status on the default branch; an open entry's filing commit is then in `filer`."""
        import ledger as L
        import ledgerboard as LB  # sibling SYNC file: the ledger's format, read once
        if self.io is not None and self.text is not None and (why := LB.version_problem(self.text) or L.v2_unread(self.rel, self.io)):
            return self.unseen(f"Status: cannot read {self.rel} on origin/{self.base} — {why}")
        if self.unread:   # there, and not read: not a repo with no ledger (TD-489)
            return self.unseen(f"Status: cannot see — {self.unread}")
        if self.text is None:
            return self.unseen(f"Status: cannot see — no {L.LEDGER_REL} on origin/{self.base} (nor a {L.LEDGER_DIR_REL}/)")
        ent = next((e for e in LB.entries(self.text) if LB._num(e["id"]) == self.n), None)
        if ent is None:
            return self._not_open_line()
        self.filer = self._filed_by(ent["id"])
        status = (ent["fields"].get("status") or "(no Status)").strip()
        return f"Status on origin/{self.base}{self.stale}: " + (status if len(status) <= 200 else status[:199] + "…")

    def _not_open_line(self) -> str:
        """The Status line of an entry the live ledger does not hold."""
        import ledgerboard as LB
        if why := LB.version_problem(self.arch):
            return self.unseen(f"Status: {self.tid} is not in the ledger, and the archive cannot be read — {why}")
        if any(LB._num(e["id"]) == self.n for e in LB.entries(self.arch)):
            self.found += 1
            return f"Status: {self.tid} is archived on origin/{self.base}{self.stale} — resolved"
        return self.unseen(f"Status: {self.tid} is in neither the ledger nor the archive on origin/{self.base}{self.stale}")

    def _filed_by(self, eid: str) -> str | None:
        """The commit that filed the entry: the oldest that wrote its heading is the squash of the PR that did
        (a line-anchored -G, never -S: the seed's template comment holds `## TD-001:` too);
        an entry filed after a split (v2) has no such commit: the one that added its file."""
        import ledger as L
        import ledgerboard as LB
        ref = f"refs/remotes/origin/{self.base}"
        added = self.git("log", "--reverse", "--format=%H", "-G", f"^## {re.escape(eid)}:", ref, "--", L.LEDGER_REL)
        efile = LB.entry_path(self.rel, eid, self.io[0]) if self.io and self.io[0](self.rel) is not None else None
        if not (added or "").strip() and efile:
            added = self.git("log", "--reverse", "--format=%H", "--diff-filter=A", ref, "--", efile)
        return (added or "").split("\n")[0] or None

    def pr_lines(self, f: "GitHub | GitLab | None") -> list[str]:
        """A line for each PR whose title, body or head branch names the id; each that is open or merged and did not file it counts."""
        lines: list[str] = []
        try:
            prs, full = self._prs(f or backend(self.root))
            if full:   # the search is a superset: a full page may have dropped the PR that names it
                lines.append(self.unseen(f"PRs: cannot see all — the search filled its page of {PR_SEARCH_LIMIT}"))
            naming = [p for p in prs if any(self.names.search(p.get(k) or "") for k in ("title", "body")) or self.on_branch(p.get("head") or "")]
        except ForgeUnreadable as e:
            return [*lines, self.unseen(f"PRs: cannot see — {e}")]
        for p in sorted(naming, key=lambda p: p.get("number") or 0):
            why = ("  (filed the entry: not in flight)" if self.filer and p.get("merge_sha") == self.filer
                   else "" if p.get("state") in ("open", "merged") else "  (closed unmerged: not in flight)")
            self.found += not why
            lines.append(f"PR {p.get('ref')} {p.get('state')}  {p.get('head') or '?'}  {p.get('title') or ''}{why}")
        return lines

    def _prs(self, f: "GitHub | GitLab") -> tuple[list[dict], bool]:
        """(the PRs the forge's search gives for the id, whether a page of it was full)."""
        import entry_id as I
        got, full = {}, False
        for q in dict.fromkeys(x for name in self.listed for x in (f"{name}-{self.n}", I.spell(self.n, name))):   # TD-24 or TD-024: both
            page = f.prs_naming(q, PR_SEARCH_LIMIT)
            full = full or len(page) >= PR_SEARCH_LIMIT
            for p in page:
                got.setdefault(p.get("number"), p)
        return list(got.values()), full

    def branch_lines(self) -> list[str]:
        if self.live is None:
            return [self.unseen("branches: cannot see — `git ls-remote origin` failed")]
        lines = []
        for ref in self.live:
            hit = self.on_branch(ref)
            if hit:
                self.found += 1
                lines.append(f"branch origin/{ref}")
            elif hit is None:
                lines.append(self.unseen(f"branch origin/{ref}: cannot see — its tree was not fetched or its ledger not read, "
                                         f"so whether it holds {self.tid} is not known"))
        return lines

    def verdict(self) -> tuple[str, int]:
        if self.found:
            return f"{self.tid}: in flight — an open PR or a branch: reconcile with it; merged or archived: verify on {self.base}", 1
        if self.blind:
            return f"{self.tid}: cannot tell — see the line above that could not be read", 2
        return f"{self.tid}: nothing in flight", 0


def in_flight(root: "Path | str", tid: str,
              f: "GitHub | GitLab | None" = None, timeout: float = 30.0) -> tuple[list[str], int]:
    """Is ledger entry `tid` (TD-NNN) already being worked — cadence.md §2.9's check before a TD,
    or one step of one, and again right before the work starts. Three lookups, one line each:
    the PRs naming the id in any state, origin's branches naming it (`td137-…`, `TD-137-…`), and
    the entry's Status on origin/<default> after a fetch of it. (lines, rc): rc 1 when an open
    or merged PR (other than the one that filed the entry) or a branch names it, or the entry is
    archived there; 0 when nothing does; 2 when a lookup could not be made or the id is in
    neither file — a "cannot see" is never "none". The filing PR is known by its squash commit,
    so in a repo that merges with merge commits it is counted (the safe direction); a merged PR
    naming the id only in its since-deleted head branch is not found (the search reads titles
    and bodies)."""
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import entry_id as I  # sibling SYNC script: the form of an entry's id (TD-358)
    typed = I.shaped(tid) or I.shaped(re.sub(rf"(?i)^\s*{I.TD}(?=\d)", f"{I.TD}-", tid))   # `td137` too, as branches write it
    if typed is None:
        return [f"{tid!r} is not a ledger id (TD-NNN)"], 2
    look = _Flight(Path(root), timeout)
    if why := look.read_ledger(typed):
        return [f"{typed}: {why}"], 2
    look.list_branches()
    status = look.status_line()   # first: the PR lines tell the PR that filed the entry by it
    lines = [*look.pr_lines(f), *look.branch_lines(), status]
    said, rc = look.verdict()
    return [*lines, said], rc


def _ts(s: str | None) -> datetime | None:
    """An ISO time as an aware datetime; a bare date or a zoneless time reads as UTC, so
    `--since 2026-10-01` compares with GitLab's zoned merged_at instead of raising."""
    try:
        t = datetime.fromisoformat(str(s).replace("Z", "+00:00")) if s else None
    except ValueError:
        return None
    return t.replace(tzinfo=timezone.utc) if t and t.tzinfo is None else t


def _names(listed: list, dir_type: str) -> list[str]:
    """A forge's directory listing as sorted names, each entry whose ``type`` is ``dir_type`` ending in ``/``."""
    return sorted(str(e["name"]) + ("/" if e.get("type") == dir_type else "")
                  for e in listed if isinstance(e, dict) and e.get("name"))


def _objects(text: str, cli: str) -> list[dict]:
    """A forge's JSON answer as a list of objects; ForgeUnreadable for any other shape, never an empty list."""
    try:
        got = json.loads(text)
    except ValueError as e:
        raise ForgeUnreadable(f"{cli} gave unparseable JSON ({e})") from None
    if not isinstance(got, list) or not all(isinstance(x, dict) for x in got):
        raise ForgeUnreadable(f"{cli} gave no list of objects")
    return got


def _pages(text: str) -> list:
    """`glab api --paginate` output as one list. How glab 1.123 joins pages was not read
    (TD-104's facts came from one-page answers); gh writes them back to back (`[..][..]`),
    so each JSON value is decoded in turn and the lists are joined either way."""
    out, dec, i, text = [], json.JSONDecoder(), 0, text.strip()
    while i < len(text):
        v, i = dec.raw_decode(text, i)
        out += v if isinstance(v, list) else [v]
        while i < len(text) and text[i].isspace():
            i += 1
    return out


def show(v: object) -> str:
    """A setting's value as one `name=value` line carries it: true/false/null, a plain word
    as is, anything with a newline, a quote or a space as a JSON string (GitLab's template)."""
    if v is None:
        return "null"
    if isinstance(v, bool):
        return "true" if v else "false"
    v = str(v)
    return v if re.fullmatch(r"[A-Za-z0-9_.:-]+", v) else json.dumps(v)


def unshow(v: str) -> bool | str:
    """show()'s inverse: true/false as booleans, a JSON string as its text, else the word."""
    if v in ("true", "false"):
        return v == "true"
    if v.startswith('"'):
        try:
            return json.loads(v)
        except ValueError:
            pass
    return v


def repo_key(line: str) -> tuple[str, str] | None:
    """(host, owner/repo) of a machine-scope list line (remote_repos.txt, no_auto_delete.txt):
    `host/owner/repo` (`host/group/sub/repo` on GitLab), or the older `owner/repo`, which
    reads as github.com. None when the line is neither."""
    parts = line.strip().strip("/").split("/")
    if len(parts) == 2 and all(parts):
        return "github.com", "/".join(parts).lower()
    if len(parts) >= 3 and all(parts) and "." in parts[0]:
        return parts[0].lower(), "/".join(parts[1:]).lower()
    return None


# --- CLI (adopt_repo_settings.sh) -------------------------------------------


def _named(slug: str) -> tuple[str, str]:
    """repo_key() of a repo given by name; ForgeUnreadable where it names none."""
    key = repo_key(slug)
    if key is None:
        raise ForgeUnreadable(f"{slug!r} is neither owner/repo nor host/owner/repo")
    return key


def _for_slug(slug: str) -> "GitHub | GitLab":
    key = _named(slug)
    # the checkout's own origin is classified with its forge setting, so a GitLab host not
    # named gitlab.* (forge = "gitlab") is still GitLab to adopt_repo_settings.sh
    kind, here = origin_forge(Path("."))
    if is_gitlab_host(key[0]) or (kind == "gitlab" and here and here.lower() == f"{key[0]}/{key[1]}"):
        return GitLab(slug=f"{key[0]}/{key[1]}")
    if kind == "github" and here and here.lower() == key[1] and github_host(".") == key[0]:
        return GitHub(slug=key[1], host=key[0])   # forge = "github": a GitHub under a name of its own
    if key[0] != "github.com" or key[1].count("/") != 1:
        raise ForgeUnreadable(forge_unread_line(key[0]))
    return GitHub(slug=key[1])


# Where to look on a host no backend reads: what its documentation said on 2026-12-23 (TD-327's design), never
# that anything is on.
_AZURE = "Secret Protection refuses a push that holds a secret, and Code Security scans dependencies; both are paid"
_SCANNING_ELSEWHERE = {
    "bitbucket.org": ("Atlassian's pipes `git-secrets-scan` and `bitbucket-dependency-scanner` run in the repo's own "
                      "pipeline, after the push"),
    "dev.azure.com": _AZURE, "ssh.dev.azure.com": _AZURE, ".visualstudio.com": _AZURE,
    "codeberg.org": "its software, Forgejo, lists no scanning of its own",
    "": ("look in the host's own settings; Bitbucket Data Center looks for secrets by default and sends an alert, and "
         "Gitea lists no scanning"),
}
_SET_FORGE = (". If this host is a GitLab or a GitHub under a name of its own, set `forge` in docs/cadence.toml and run "
              "this again")


def scanning_elsewhere(host: str | None) -> str | None:
    """The one line for a host no backend reads; None for no host, or one a backend does read (its `forge`
    setting is then what is wrong, and that has its own line)."""
    if not host or host == "github.com" or is_gitlab_host(host):
        return None
    key = ".visualstudio.com" if host.endswith(".visualstudio.com") else host
    what = _SCANNING_ELSEWHERE.get(key)
    if what is None:   # a host not known here: the setting may be what is missing, unless this checkout's names its forge
        named = host == _origin(Path("."))[0] and setting(".") in UNBUILT
        what = _SCANNING_ELSEWHERE[""] + ("" if named else _SET_FORGE)
    return f"scanning: not checked on {host}: {what}. `osv-scanner` reads a lock file by hand, whatever the host"


def _scanning_cli(slug: str | None, names: list[str] | None) -> int:
    """`scanning` (names None) and `set-scanning`."""
    try:
        f = _for_slug(slug or origin_slug("."))
    except ForgeUnreadable as e:
        key = repo_key(slug) if slug else None
        line = scanning_elsewhere(key[0] if key else None if slug else _origin(Path("."))[0])
        if line:
            print(line)
        print(e, file=sys.stderr)
        return 2
    path = f"{f.host}/{f.path}" if isinstance(f, GitLab) else str(f.slug)
    if names is None:
        for r in f.scanning(path):
            print("\t".join(x.replace("\t", " ").replace("\n", "\\n") for x in r if x))
        return 0
    done = f.set_scanning(path, names)
    for name, why in done:
        print(f"applied\t{name}" if why is None else f"refused\t{name}\t{why}")
    return 1 if any(why is not None for _, why in done) else 0


def _auto_rebase_cli(slug: str, *, write: bool) -> int:
    """`auto-rebase` and `set-auto-rebase`."""
    try:
        f = _for_slug(slug)
    except ForgeUnreadable as e:
        print(e, file=sys.stderr)
        return 2
    path = f"{f.host}/{f.path}" if isinstance(f, GitLab) else str(f.slug)
    if not write:
        for r in f.auto_rebase(path):
            print("\t".join(" ".join(x.split()) for x in r if x))
        return 0
    state, why = f.set_auto_rebase(path)
    if state:
        print("\t".join(x for x in (state, AUTO_REBASE, " ".join(why.split())) if x))
    return 0 if state in ("", "applied") else 1


def sets_precheck(root: "Path | str" = ".") -> bool:
    """Whether the checkout's docs/cadence.toml sets `precheck`; ForgeUnreadable where the file cannot be read."""
    try:
        here = str(Path(__file__).resolve().parent)
        if here not in sys.path:
            sys.path.insert(0, here)
        import cadence_config as C
        top = C.repo_root(str(root))
        if top is None:
            raise ForgeUnreadable("this is no checkout, so its docs/cadence.toml cannot be read")
        return bool(C.resolve("precheck", C.sources(top))[0])
    except ForgeUnreadable:
        raise
    except Exception as e:   # noqa: BLE001 — no helper, or a file it rejects: said, never read as unset
        raise ForgeUnreadable(f"docs/cadence.toml: {e}") from None


def _gate_cli(slug: str | None, *, write: bool, refuses: bool) -> int:
    """`required-precheck` and `require-precheck`: with no slug the checkout's own repo, whose settings file is here."""
    try:
        f = _for_slug(slug or origin_slug("."))
    except ForgeUnreadable as e:
        key = repo_key(slug) if slug else None
        host = key[0] if key else None if slug else _origin(Path("."))[0]
        if scanning_elsewhere(host):
            print(f"{GATE}: not checked on {host}: look in the host's own settings for one that refuses a merge "
                  f"without a passing {PRECHECK} status")
        print(e, file=sys.stderr)
        return 2
    if refuses:
        print(f.gate_refuses)
        return 0
    path = f"{f.host}/{f.path}" if isinstance(f, GitLab) else str(f.slug)
    try:
        held = None if slug else sets_precheck()
    except ForgeUnreadable as e:
        if not write:
            print(f"{GATE}\tunreadable\t{e}")
            return 0
        print(f"refused\t{GATE}\t{e}")
        return 1
    if not write:
        print("\t".join(" ".join(x.split()) for x in f.gate(path, held) if x))
        return 0
    why = f.set_gate(path, held)
    print(f"applied\t{GATE}" if why is None else f"refused\t{GATE}\t{why}")
    return 0 if why is None else 1


def _merged_pr_cli(sha: str, into: str, within: float) -> int:
    if not re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", sha):
        print(f"merged-pr: {sha!r} is not a full commit sha", file=sys.stderr)
        return 2
    try:
        yes, said = merged_pr(backend(".", spent={"t": 0.0, "hit": False}, per_call=within, total=within), sha, into)
    except ForgeUnreadable as e:
        print(f"the forge could not be asked: {e}", file=sys.stderr)
        return 2
    print(said)
    return 0 if yes else 1


def origin_slug(root: "Path | str") -> str:
    """The SLUG of the repo at root, from origin (never `gh repo view`, which prefers an
    upstream remote, TD-058): owner/repo on github.com, host/owner/repo on a GitHub under
    another name, host/path on GitLab."""
    kind, slug = origin_forge(Path(root))
    if kind == "github" and slug:
        host = github_host(root)
        return f"{host}/{slug}" if host else slug
    if kind == "gitlab" and slug:
        return slug
    if kind == "other":
        raise ForgeUnreadable(forge_unread_line(slug or "?"))
    raise ForgeUnreadable("origin names no repo the forge can be asked about")


# --- The squash message (TD-232, TD-177's design: docs/plans/2026-10-31-merged-by-trailer.md, 2–3) ------
# A cadence merge writes its own squash message, ending in one trailer paragraph that names who
# wrote, reviewed, checked and merged the change. squash_message() is the pure part; the model and
# the merger's name are read exactly as git-hooks/prepare-commit-msg reads them (cadence.md §9.9).

IN_FLIGHT_HELP = """Is ledger entry TD-NNN already being worked (cadence.md §2.9)?

Prints the PRs naming the id in any state, origin's branches naming it, and the entry's Status on origin's default
branch (fetched first). Exit 1: an open or merged PR (not the one that filed the entry) or a branch names it, or it
is archived. Exit 0: nothing does. Exit 2: a lookup could not be made, or the id is in neither the ledger nor the
archive: unchecked, never nothing.

The id is typed in either form a repo with its own name has (cadence.md §2.2), in any case, and is found by its number. A
branch names an entry as `TD-137` or `td137`; with another prefix only by an id some ledger holds: `fix-sl-9` names nothing
unless there is an SL-009, on the default branch or in that branch's own tree."""

SQUASH_HELP = """Compose PR N's squash message (cadence.md §4.2) into OUT/subject, OUT/body and OUT/sha. Merges nothing.

The subject is `<title> (#<n>)` (GitLab `(!<n>)`). The body is the PR's commits, then one trailer paragraph,
last. One commit gives its body; several give each as `* <subject>` and its body, oldest first. The
trailers are the ones cadence.md §4.2 lists, in its order: Co-Authored-By once per email with case ignored, the
commits' own before the authors not among them; Agent-Model every distinct model the commits name, first seen first.

Merged-by names the merging session as the commit hook reads it (cadence.md §9.9). The model is the first line of
$AGENT_MODEL_FILE when that is a regular, readable file (an unterminated line counts, NUL bytes are dropped), else
$AGENT_MODEL; an empty first line falls through to it. Then, in the C locale whatever the session's, blanks at both ends
(space, tab, LF, VT, FF, CR) are stripped, and the value is kept only as printable ASCII words single-spaced, at most
120 bytes: one that fails is left out, with no fallback. An AGENT_NAME that is not [A-Za-z0-9._-]+ is refused."""


class SquashRefused(Exception):
    """The message cannot be composed (no name to merge under, a bad AGENT_NAME): no merge."""


# The keys the composed paragraph carries. The first two are lifted out of each commit's own trailer
# paragraph; the last four only the gate file and the command write, so a commit's copy is dropped.
CARRIED = ("co-authored-by", "agent-model")
WRITTEN = ("review", "precheck", "merged-by", "merge-override")
_C_SPACE = b" \t\n\v\f\r"
_MODEL_RE = re.compile(rb"[\x21-\x7e]+( [\x21-\x7e]+)*")
_NAME_RE = re.compile(r"[A-Za-z0-9._-]+")
MODEL_MAX = 120
_TRAILER_LINE_RE = re.compile(r"^([A-Za-z0-9][A-Za-z0-9-]*)[ \t]*:[ \t]*(.*)$")


def agent_model(env: "Mapping[str, str] | None" = None) -> str | None:
    """The model the commit hook writes as `Agent-Model:`, read as it reads it (TD-177's design 3): the
    first line of $AGENT_MODEL_FILE when it is a regular, readable file (an unterminated line counts,
    NUL bytes dropped as bash's `read -r` drops them); an empty first line or file falls through to
    $AGENT_MODEL; then C-locale blanks stripped at both ends, and the value kept only when it is
    printable ASCII words single-spaced, at most 120 bytes. None otherwise — never a fallback after a
    value fails."""
    env = os.environ if env is None else env
    raw = b""
    path = env.get("AGENT_MODEL_FILE") or ""
    if path and os.path.isfile(path) and os.access(path, os.R_OK):
        try:
            with open(path, "rb") as f:
                raw = f.readline().split(b"\n", 1)[0].replace(b"\0", b"")
        except OSError:
            raw = b""
    if not raw:
        raw = os.fsencode(env.get("AGENT_MODEL") or "")
    raw = raw.strip(_C_SPACE)
    if len(raw) > MODEL_MAX or not _MODEL_RE.fullmatch(raw):
        return None
    return raw.decode("ascii")


def merged_by(env: "Mapping[str, str] | None" = None, user_name: str | None = None) -> str:
    """The `Merged-by:` value: `<AGENT_NAME> (<model>)`, `<AGENT_NAME>` with no model, or the person's
    git user.name with no AGENT_NAME. Raises SquashRefused for an AGENT_NAME that fails the hook's
    check (never falling through to the person's name) or when there is no name at all."""
    env = os.environ if env is None else env
    name = env.get("AGENT_NAME") or ""
    if name:
        if not _NAME_RE.fullmatch(name):
            raise SquashRefused(f"AGENT_NAME {name!r} is not [A-Za-z0-9._-]+ — a merge that cannot say "
                                "who made it is not made")
        model = agent_model(env)
        return f"{name} ({model})" if model else name
    who = " ".join((user_name or "").split())
    if not who:
        raise SquashRefused("no AGENT_NAME and no git user.name — a merge that cannot say who made it is not made")
    return who


def _parsed_trailers(message: str) -> list[tuple[str, str]]:
    """(key lowercased, value) of each trailer git itself finds in `message` — `git interpret-trailers
    --parse`, git's own rule for which last paragraph is a trailer block — with whitespace runs
    collapsed so a folded line compares equal to its raw form."""
    try:
        out = subprocess.run(["git", "interpret-trailers", "--parse", "--no-divider"], input=message,
                             capture_output=True, text=True, timeout=30, check=False)
    except (OSError, subprocess.SubprocessError) as e:
        raise SquashRefused(f"git interpret-trailers could not run: {e}") from e
    if out.returncode:
        raise SquashRefused(f"git interpret-trailers failed: {out.stderr.strip()}")
    found = []
    for line in out.stdout.splitlines():
        m = _TRAILER_LINE_RE.match(line)
        if m:
            found.append((m.group(1).lower(), " ".join(m.group(2).split())))
    return found


def _one_line(value: str) -> str:
    """`value` with every run of whitespace, line breaks included, one space: a composed trailer
    value can never start a line of its own."""
    return " ".join(value.split())


def _paragraphs(text: str) -> list[list[str]]:
    """Paragraphs as git splits them: lines on `\n` alone, blank when only space, tab or CR."""
    paras, cur = [], []
    for line in text.split("\n"):
        if line.strip(" \t\r"):
            cur.append(line)
        elif cur:
            paras.append(cur)
            cur = []
    if cur:
        paras.append(cur)
    return paras


def split_commit(message: str) -> tuple[str, str, list[tuple[str, str]]]:
    """(subject, body, lifted) of one commit's message: the body keeps every line but the six keys
    of the trailer paragraph git finds (a carried key's (key, value) is in `lifted`, a written key's
    is dropped); a paragraph left empty is dropped. Lines git does not read as trailers stay text."""
    lines = message.replace("\r\n", "\n").lstrip("\n").split("\n")
    subject = lines[0].strip(" \t\r")
    paras = _paragraphs("\n".join(lines[1:]))
    lifted: list[tuple[str, str]] = []
    # git looks past a trailing paragraph of comment lines for the trailer block
    tail = len(paras)
    while tail > 0 and all(line.startswith("#") for line in paras[tail - 1]):
        tail -= 1
    parsed = _parsed_trailers(message) if tail else []
    if parsed:
        keep, last = [], paras[tail - 1]
        i = 0
        while i < len(last):
            j = i + 1
            while j < len(last) and last[j][:1] in (" ", "\t"):   # a folded continuation
                j += 1
            whole = " ".join(" ".join(last[i:j]).split())
            m = _TRAILER_LINE_RE.match(whole)
            key = m.group(1).lower() if m else None
            if m and (key, " ".join(m.group(2).split())) in parsed and key in CARRIED + WRITTEN:
                if key in CARRIED and m.group(2).strip():
                    lifted.append((key, _one_line(m.group(2))))
            else:
                keep.extend(last[i:j])
            i = j
        paras = paras[:tail - 1] + ([keep] if keep else []) + paras[tail:]
    body = "\n\n".join("\n".join(p) for p in paras)
    return subject, body, lifted


def _email(value: str) -> str:
    m = re.search(r"<([^<>]*)>\s*$", value)
    return (m.group(1) if m else value).strip().lower()


def _commit_parts(commits: list[dict]) -> tuple[list[str], list[str], list[str]]:
    """(each commit's text in the squash's body, the co-authors, the models), oldest commit first; each name once."""
    parts, coauthors, models = [], [], []
    for c in commits:
        subject, body, lifted = split_commit(c.get("message") or "")
        for key, value in lifted:
            if key == "co-authored-by" and _email(value) not in {_email(v) for v in coauthors}:
                coauthors.append(value)
            elif key == "agent-model" and value not in models:
                models.append(value)
        parts.append(body if len(commits) == 1 else f"* {subject}" + (f"\n\n{body}" if body else ""))
    for c in commits:
        name, email = _one_line(c.get("author_name") or ""), _one_line(c.get("author_email") or "")
        if email and email.lower() not in {_email(v) for v in coauthors}:
            coauthors.append(f"{name} <{email}>" if name else f"<{email}>")
    return parts, coauthors, models


def _gate_trailers(gate: list[str]) -> list[str]:
    """The gate file's Review: and Precheck: lines, each a whole trailer with a value."""
    found = [m for line in gate if (m := _TRAILER_LINE_RE.match(line))]
    return [f"{m.group(1)}: {_one_line(m.group(2))}" for m in found if m.group(1) in ("Review", "Precheck") and m.group(2).strip()]


def squash_message(title: str, ref: str, commits: list[dict], gate: list[str], merger: str,
                   override: str | None = None) -> tuple[str, str]:
    """(subject, body) of the squash: `<title> (<ref>)`; a one-commit PR's body is that commit's body,
    a longer one's each commit oldest first as `* <subject>` then its body; then one blank line and
    the trailer paragraph, last: Co-Authored-By (the commits' own, deduplicated on the address with
    case ignored, then every commit author not yet named), Agent-Model (distinct, first seen), the
    gate file's Review: and Precheck: lines, Merge-override: (with `override`, already one line), and
    Merged-by: `merger`. `commits` are {message, author_name, author_email}, oldest first."""
    if not commits:
        raise SquashRefused("the PR has no commits to compose — a squash with no trailers is never written")
    parts, coauthors, models = _commit_parts(commits)
    trailers = [f"Co-Authored-By: {v}" for v in coauthors] + [f"Agent-Model: {v}" for v in models] + _gate_trailers(gate)
    if override is not None:
        trailers.append(f"Merge-override: {_one_line(override)}")
    trailers.append(f"Merged-by: {_one_line(merger)}")
    text = "\n\n".join(p for p in parts if p)
    body = (f"{text}\n\n" if text else "") + "\n".join(trailers) + "\n"
    return f"{title} ({ref})", body


def read_gate(path: str, n: int) -> tuple[str, list[str], str | None]:
    """(expect, its lines, the unverified line's `<exit> <rows>` or None) of the gate file
    `check_cadence.py --pr <n> --trailers` wrote. Raises SquashRefused when there is no such file,
    it is empty (the gate judged nothing), it is another PR's, or it names no head."""
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.read().split("\n")
    except (OSError, ValueError) as e:
        raise SquashRefused(f"no gate file to compose from ({e}) — run check_cadence.py --pr {n} --trailers FILE") from None
    lines = [ln for ln in lines if ln.strip()]
    if not lines:
        raise SquashRefused("the gate file is empty: the cadence check could not read the PR, or --expect named another head — nothing is composed (cadence.md §4.2)")
    if f"pr {n}" not in lines[:1]:
        raise SquashRefused(f"the gate file is not PR {n}'s (it starts {lines[0][:40]!r})")
    expect = next((ln[7:].strip() for ln in lines if ln.startswith("expect ")), "")
    if not re.fullmatch(r"[0-9a-f]{7,64}", expect):
        raise SquashRefused("the gate file names no head (`expect <sha>`) — nothing is composed")
    marks = [ln for ln in lines if ln.startswith("unverified")]
    unverified = None
    if marks:   # `unverified <exit> <rows>` exactly: a malformed mark never reads as a pass
        m = re.fullmatch(r"unverified (\d+) ([A-Za-z,-]+)", marks[0].strip())
        if len(marks) > 1 or not m:
            raise SquashRefused(f"the gate file's {marks[0][:40]!r} is not `unverified <exit> <rows>` — nothing is composed")
        unverified = f"{m.group(1)} {m.group(2)}"
        # an unverified file carries no Review: or Precheck: the gate attested nothing
        lines = [ln for ln in lines if not re.match(r"(Review|Precheck)\s*:", ln)]
    return expect, lines, unverified


def squash_files(f: GitHub | GitLab, n: int, gate: str, out: str, why: str | None, env: "dict | None" = None) -> None:
    """`forge.py squash-message`: DIR/subject, DIR/body and DIR/sha for PR n, composed from the gate
    file and the PR's commits (TD-177's design 2). Merges nothing. Raises SquashRefused or
    ForgeUnreadable with the reason when it composes nothing."""
    for name in ("subject", "body", "sha"):   # a refusal leaves no earlier run's files behind
        try:
            os.unlink(os.path.join(out, name))
        except FileNotFoundError:
            pass
    expect, lines, unverified = read_gate(gate, n)
    override = None
    if unverified is not None:
        if why is None:
            raise SquashRefused(f"the gate did not pass (unverified {unverified}) — compose only with "
                                "--unverified \"<why>\", said in the PR (cadence.md §4.2)")
        why_line = _one_line(why).encode("utf-8")[:200].decode("utf-8", "ignore").strip()
        if not why_line:
            raise SquashRefused("--unverified needs a why")
        override = f"{_one_line(unverified)} — {why_line}"
    elif why is not None:
        raise SquashRefused("--unverified with a gate file that passed: there is nothing to override")
    if not hasattr(f, "commit_list"):
        raise SquashRefused("this forge has no PR commits to compose from")
    pr = f.pr(n)
    commits = f.commit_list(n)
    user = subprocess.run(["git", "config", "user.name"], capture_output=True, text=True,
                          check=False).stdout.strip()
    subject, body = squash_message(_one_line(pr.get("title") or ""), f.ref(n), commits, lines,
                                   merged_by(env, user), override)
    os.makedirs(out, exist_ok=True)
    for name, text in (("subject", subject), ("body", body), ("sha", expect)):
        with open(os.path.join(out, name), "w", encoding="utf-8") as fh:
            fh.write(text)


def _parse(argv: list[str] | None) -> argparse.Namespace:
    ap = argparse.ArgumentParser(description="the forge adapter (TD-103)")
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("check")
    h = sub.add_parser("has-cli")
    h.add_argument("slug", nargs="?")
    sub.add_parser("origin-slug")
    w = sub.add_parser("wanted")
    w.add_argument("slug")
    w.add_argument("--no-auto-delete", action="store_true")
    s = sub.add_parser("repo-settings")
    s.add_argument("slug")
    p = sub.add_parser("patch-settings")
    p.add_argument("slug")
    p.add_argument("pairs", nargs="+")
    for cmd in ("auto-rebase", "set-auto-rebase"):
        sub.add_parser(cmd).add_argument("slug")
    c = sub.add_parser("scanning")
    c.add_argument("slug", nargs="?")
    e = sub.add_parser("set-scanning")
    e.add_argument("slug")
    e.add_argument("names", nargs="+")
    g = sub.add_parser("required-precheck")
    g.add_argument("slug", nargs="?")
    g.add_argument("--refuses", action="store_true", help="print instead what the forge will refuse once require-precheck has run")
    sub.add_parser("require-precheck")
    n = sub.add_parser("nothing-left")
    n.add_argument("number", type=int)
    m = sub.add_parser("merged-pr")
    m.add_argument("sha")
    m.add_argument("--into", required=True, metavar="BRANCH")
    m.add_argument("--within", type=float, default=60.0, metavar="S", help="seconds all its forge calls may take together (default 60)")
    i = sub.add_parser("in-flight", description=IN_FLIGHT_HELP, formatter_class=argparse.RawDescriptionHelpFormatter)
    i.add_argument("id")
    q = sub.add_parser("squash-message", description=SQUASH_HELP, formatter_class=argparse.RawDescriptionHelpFormatter)
    q.add_argument("number", type=int)
    q.add_argument("--gate", required=True, help="the file check_cadence.py --pr N --trailers wrote")
    q.add_argument("--out", required=True, help="the directory to write subject, body and sha into")
    q.add_argument("--unverified", metavar="WHY", help="compose a gate file that did not pass, saying why")
    return ap.parse_args(argv)


def _say(why: object, rc: int) -> int:
    print(why, file=sys.stderr)
    return rc


def _squash_cli(a: argparse.Namespace) -> int:
    try:
        squash_files(backend("."), a.number, a.gate, a.out, a.unverified)
    except (SquashRefused, ForgeUnreadable) as e:
        return _say(f"squash-message: refused — {e}", 2)
    return 0


def _in_flight_cli(a: argparse.Namespace) -> int:
    try:
        out, rc = in_flight(".", a.id)
    except Exception as e:   # noqa: BLE001 — a crash is "cannot tell" (2), never "in flight" (1)
        return _say(f"{a.id}: cannot tell — in-flight failed: {type(e).__name__}: {e}", 2)
    import nudge_user_attention as N  # sibling SYNC script, which in_flight() needed too
    N.lossy_stdout()   # a line can name a file of the ledger, by a name that is not UTF-8 (TD-555)
    print("\n".join(out))
    return rc


def _origin_slug_cli() -> int:
    try:
        print(origin_slug("."))
    except ForgeUnreadable as e:
        return _say(e, 3 if by_setting(origin_forge(Path("."))[1] or "") else 2)
    return 0


def _nothing_left_cli(a: argparse.Namespace, f: GitHub | GitLab) -> int:
    try:
        pr = f.pr(a.number)
    except ForgeUnreadable as e:
        return _say(e, 2)
    if pr.get("state") != "open":
        print(f"{f.ref(a.number)} is {pr.get('state') or 'not open'}, not open — nothing to close")
        return 1
    left = nothing_left(".", pr.get("base"), pr.get("head_sha"))
    if left is None:
        return _say(f"cannot tell: {f.ref(a.number)}'s head {pr.get('head_sha') or '?'} or "
                    f"origin/{pr.get('base') or '?'} is not here (git fetch origin)", 2)
    print(f"{f.ref(a.number)} nothing left to merge — close it as superseded" if left
          else f"{f.ref(a.number)} has changes left to merge")
    return 0 if left else 1


def _wanted_cli(a: argparse.Namespace, f: GitHub | GitLab) -> int:
    sys.stdout.write("".join(f"{k}={show(v)}\n" for k, v in f.settings_wanted.items()
                             if not (a.no_auto_delete and k == f.auto_delete)))
    return 0


def _settings_cli(a: argparse.Namespace, f: GitHub | GitLab) -> int:
    """`repo-settings` and `patch-settings`."""
    try:
        key = _named(a.slug)   # an empty one names none, and _for_slug was not asked about it
    except ForgeUnreadable as e:
        return _say(e, 2)
    slug = f"{key[0]}/{key[1]}" if isinstance(f, GitLab) else key[1]
    try:
        if a.cmd == "repo-settings":
            sys.stdout.write(f.settings_lines(slug))
        else:
            f.patch_settings(slug, a.pairs)
    except ForgeUnreadable as e:
        return _say(e, 1)
    return 0


def _missing_cli(why: str | None) -> int:
    return _say(why, 2) if why else 0


# what runs each command: first those that find their own forge, then those handed the one of their slug or of this checkout
_ALONE: dict[str, Callable[[argparse.Namespace], int]] = {
    "squash-message": _squash_cli,
    "in-flight": _in_flight_cli,
    "merged-pr": lambda a: _merged_pr_cli(a.sha, a.into, a.within),
    "auto-rebase": lambda a: _auto_rebase_cli(a.slug, write=False),
    "set-auto-rebase": lambda a: _auto_rebase_cli(a.slug, write=True),
    "scanning": lambda a: _scanning_cli(a.slug, None),
    "set-scanning": lambda a: _scanning_cli(a.slug, a.names),
    "required-precheck": lambda a: _gate_cli(a.slug, write=False, refuses=a.refuses),
    "require-precheck": lambda _a: _gate_cli(None, write=True, refuses=False),
    "origin-slug": lambda _a: _origin_slug_cli(),
}
_ON_FORGE: dict[str, Callable[[argparse.Namespace, GitHub | GitLab], int]] = {
    "has-cli": lambda _a, f: _missing_cli(f.missing()),
    "check": lambda _a, f: _missing_cli(f.check()),
    "nothing-left": _nothing_left_cli,
    "wanted": _wanted_cli,
    "repo-settings": _settings_cli,
    "patch-settings": _settings_cli,
}


def main(argv: list[str] | None = None) -> int:
    a = _parse(argv)
    if a.cmd in _ALONE:
        return _ALONE[a.cmd](a)
    try:
        f = backend(".") if not getattr(a, "slug", None) else _for_slug(a.slug)
    except ForgeUnreadable as e:
        return _say(e, 2)
    return _ON_FORGE[a.cmd](a, f)


if __name__ == "__main__":
    sys.exit(main())
