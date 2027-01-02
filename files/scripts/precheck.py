#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/precheck.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""precheck: run the repo's own checks on a PR's head, in a clean worktree, and record the
verdict on the PR (TD-117, cadence.md §4.12).

    precheck.py --pr N          run the repo's `precheck` command (docs/cadence.toml) on PR N's
                                head commit, then record a `cadence/precheck` commit status on it
    precheck.py --commit SHA    the same on a commit of origin's default branch (TD-151): its
                                head, for an orchestrator that promotes only a green main
    precheck.py --pr N --expect SHA
                                the same, refusing (exit 2) unless the PR's head is SHA (a
                                full sha or a prefix) — the commit just pushed (TD-186)
    precheck.py ... --no-record run it and record nothing (a trial)
    precheck.py --pr N --no-reuse
                                run it even when an earlier head of the PR has the same tree and
                                passed (TD-245; see "A head whose tree already passed")
    precheck.py --pr N --fork-ok
                                run it on a fork's PR, which is otherwise refused (TD-207) —
                                the person's flag, after reading the diff, never a session's

The merge gate runs it: the session that runs the cadence check (docs/procedures/cadence.md)
runs this first when `precheck` is set, and check_cadence.py's ci row reads the status. A
`--no-verify` push or a cloud session's push skips a hook; it cannot skip the gate.

The command is the repo's, read from the checkout this runs in (its docs/cadence.toml, never
the PR's — a PR cannot change the check it is judged by before it merges). It runs with bash
from the root of a detached worktree at the head commit, fetched from origin as the forge
serves it — with --commit, origin's default branch is fetched and the
commit must be on it (an ancestor of its tip, or the tip), stdin closed, its output streamed; that worktree is
removed afterwards, also when the precheck is stopped by SIGTERM or SIGHUP (`timeout`, a stopped background
task; one the caller ignores, as under `nohup`, stays ignored), which then kills the command's process group,
exits 128 + the signal and records nothing (TD-210); a further stop cuts neither the kill nor the removal short (TD-468). A fresh worktree has no installed dependencies, so the command sets up
what it needs (`pdm install && pdm run test`). The worktree is made on disk, in `CADENCE_PRECHECK_DIR`, else
`/var/tmp/agent-cadence-<uid>` (this user's own, 0700), never a tmpfs temp directory, where it and its installs
would be memory (TD-306); when that directory cannot be made or is not this user's, it goes in the temp
directory, said on stderr.
The command starts with its OOM score raised to 1000 (TD-307; a raise the machine refuses is ignored), so when memory runs out the kernel ends a
suite's process, which can be run again, before a person's session; this process keeps its own score.

The head is the forge's, and the forge sees a push seconds after it (TD-186): a precheck started
in the same breath would test the previous head and pass it. So --pr re-reads the PR for up to
30s (PRECHECK_HEAD_WAIT, 0–600) while the head is not --expect's commit, or — without --expect —
while origin's branch (`git ls-remote`) is at another commit, or this checkout, on that branch,
holds a commit the head lacks; then it refuses, naming both shas. A fork's PR is not compared. The PASS/FAIL line and the recorded line name the full sha tested.
A run that waited for a suite slot reads the PR once more when it has one (TD-357), with or without --expect: when
the head is another commit by then, or the PR is merged or closed, it frees the slot, runs and records nothing, says
which and exits 2. A PR that cannot be read then is said in one line, and the run goes on.

A fork's PR is refused (TD-207): its head is a stranger's code, and the command would run it here
with the person's credentials in reach — the clean worktree is no sandbox. So --pr reads whether
the head is a fork's (the forge's `cross_repo`) and, when it is or the forge does not say, exits 2
before fetching it. --fork-ok runs it anyway, and the recorded status's description says so.

The command learns what the PR is compared with (TD-331): --pr fetches the PR's base branch from origin and exports
`CADENCE_PR_BASE` (its fetched ref) and `CADENCE_PR_HEAD` (the head's sha), which lint.py reads. A base that cannot be
fetched is no error, and CADENCE_PR_BASE is left out, but where the repo's `[lint] set` names a lint set nothing runs.
`CADENCE_PRECHECK_NOTE` names a file outside the worktree the command may write one line to, `lint-change +<a> -<r> fn <m>`;
a pass carries it in its description, and a line of any other shape is ignored. --commit exports none of the three.

A PR may get a narrower command (TD-155): `[precheck-paths]` in docs/cadence.toml maps globs to a
command, and when every file the PR changes (a three-dot diff against its base branch)
matches one entry's globs, that entry's command runs instead of `precheck` — the
first such entry, in the file's order. A file no entry covers, a diff that cannot be read, or
--commit runs the full `precheck`. The status's description names the command that ran. Such a
command takes no suite slot (TD-328) unless the repo's `precheck-paths-suite` is `on`, for a repo whose
docs-only command runs tests; `precheck` itself, and so every --commit run, always takes one, and a precheck
run inside the command takes no second one. How slots are counted and who goes first, and the line each run leaves
of its wait, time, CPU and memory (TD-360): suite_slot.py --help.

A run may go to another of the person's machines (TD-401): a free slot of a worker named in `suite-workers` is
taken before one here, the command runs there in place of a clean worktree here, and the status is recorded from
here. A worker that gives no verdict records nothing, and the run starts again on this machine, in its old place in
the line (suite_worker.py --help; CADENCE_SUITE_WORKERS=off uses no worker). A `[precheck-paths]` command always runs
here: a docs check such as `ledger.py --check` reads this machine's roster (TD-419).

A head whose tree already passed (TD-245): --pr first looks for an earlier head of the same PR with
the identical tree (`git rev-parse <sha>^{tree}`) — among the head's own commits not on its base and
the values this clone's reflogs saw the branch take, which keep a head a force-push replaced — that
carries a passing `cadence/precheck` for the same command and the same merge-base with the PR's base branch — its
description's `[base <12 hex>] [cmd <12 hex>]` marks (the merge-base's sha, and a
sha256 of the command, before the `: `, so a forge's cut never reaches them). A description with no such marks is
never reused. Found, the head is recorded passing as
`passed (same tree as <sha>)… [base …] [cmd …]: <cmd>`, with the twin's `[lint-change …]` mark where it has one, and
nothing runs; any change to the tree, even one byte, or another merge-base runs the command. --no-reuse, --no-record and a fork's head always run it.

The status is a commit status, not a CI run: it uses no Actions minutes, and it stays on the
commit after the session ends. Its description names the command's exit code, the time it
took and the host it ran on.

The status's description (cadence.md §4.12.10; 140 characters on GitHub, 255 on GitLab, cut with `…`) is
`<passed|exit N> in <s>s[ on <host>][ [lint-change +<a> -<r> fn <m>]][ [base <12 hex>]][ [cmd <12 hex>]]: <cmd>`,
the marks on a pass alone, [base …] with --pr. <host> is
$CADENCE_HOST, else the machine's `host-alias`, else left out, never the machine's own name (TD-240).
A red status names the failing tests (TD-227), pytest's short-summary FAILED/ERROR <nodeid> and
run_tests.sh's `FAILED: <suites>`, before the command, so that a cut falls on the command:
`exit N in <s>s on <host>: <failures>; <cmd>`. Output of any other kind adds no name; a line whose
reading fails adds `(an output line not read: <error>)` before them, counted as a name. When the names do not
all fit whole it is `exit N in <s>s on <host>: <the names that fit>, +N more`: every name shown is a whole
id, there is no command, and the count is the names left out. Every name is then in a comment on the PR (on
the commit, under --commit) that the status's target_url links to (TD-303): its first line is
`<!-- cadence/precheck <sha> -->`, its first fenced block holds one `- <id>` a line, and the command follows.
A list past one comment's size goes on in the comments it links to (`Continued: <url>`), each with the same
first line. A run whose names fit writes no comment; a comment the forge refuses is said on stderr, and the
status is recorded without the link. The command's stderr is merged into its stdout, every line still
printed, and a grandchild that holds the output open 5 s after the command exits is killed.

Exit: 0 the command passed and the status is recorded (or --no-record); 1 it failed (a failure
status is recorded); 2 nothing ran — no `precheck` set, the PR is not open, its head cannot
be fetched, its base branch cannot be fetched and the repo takes a lint set (TD-331), its head is a fork's without --fork-ok (TD-207), its head is not the pushed commit (TD-186), its head moved or it was merged or closed during the wait for a suite slot (TD-357: read the line, only a moved head is run again), a --commit that is not on origin's default branch, or a usage error; 3 it passed but the status could not be recorded (the ci row
will not see it). Stdlib only.
"""

from __future__ import annotations

import argparse
import contextlib
import fnmatch
import hashlib
import os
import re
import signal
import stat
import subprocess
import sys
import tempfile
import threading
import time
from collections.abc import Iterator
from dataclasses import dataclass
from pathlib import Path
from typing import IO

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import cadence_config as C  # noqa: E402
import check_tmp as T  # noqa: E402  # sibling SYNC script: the temp dir's reaper (TD-223)
import forge as F  # noqa: E402
import suite_slot as S  # noqa: E402  # sibling SYNC script: at most N suites at a time (TD-305)
import suite_worker as W  # noqa: E402  # sibling SYNC script: a suite on another machine (TD-401)


class Stops:
    """The handler of SIGTERM, SIGHUP and SIGINT for one run. TD-210: Python's default SIGTERM/SIGHUP ends the process
    at once, skipping every `finally`, so the clean worktree was left registered in the clone; raised as an exit, the
    `finally` removes it. TD-468: every stop raises until `ending` is set, and none after, so a second one cannot cut
    short the kill and the cleanup the first began. `ending` is set as the first statement of the block that ends the
    run, an assignment, before which Python runs no handler; until then a further stop is raised inside that block's
    `try`. Not set by the first stop itself: one raised in a hook or a `__del__` is lost, and the next must count."""

    ending = False

    def __call__(self, signum: int, _frame: object) -> None:
        if self.ending:
            return
        if signum == signal.SIGINT:
            raise KeyboardInterrupt
        print(f"precheck: stopped by signal {signum} — removing the clean worktree", file=sys.stderr, flush=True)
        raise SystemExit(128 + signum)


@contextlib.contextmanager
def stops_held() -> Iterator[None]:
    """Keep a stop that arrives inside this block until the block is over, then let it stop the run (TD-449). For
    starting a process: a stop raised inside Popen leaves the process running and nothing to end it by. Held by a
    Python handler, never a signal mask, which the command would inherit; an ignored signal stays ignored. Of several stops one is raised, and one that
    lands while the handlers are put back may leave another held: _Run's cleanup restores all three, and
    another caller would have to. check_secrets.py's run() does the same job by polling, where it waits in a loop."""
    held: list[int] = []
    was = {sig: signal.getsignal(sig) for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT)}
    try:
        for sig, handler in was.items():
            if handler is not signal.SIG_IGN:
                signal.signal(sig, lambda signum, _frame: held.append(signum))
        yield
    finally:
        for sig, handler in was.items():
            signal.signal(sig, handler)
        if held:
            signal.raise_signal(held[0])


CONTEXT = F.PRECHECK   # parity (cadence.md §7.9): check_cadence.py's row_ci reads this name


def git(*args: str, cwd: str | Path, timeout: float = 300) -> subprocess.CompletedProcess:
    return subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True,
                          timeout=timeout, check=False)


def on_default(root: str, commit: str) -> str | None:
    """TD-151: the full sha of ``commit`` once origin's default branch is fetched and the commit is
    on it (its tip or an ancestor), else None, having said why. A commit not on the default branch
    is a PR's to check, by --pr."""
    import nudge_user_attention as N  # sibling SYNC script: the default-branch rule (§9)
    base = N.default_branch(Path(root))
    ref = f"refs/remotes/origin/{base}"
    try:
        f = git("fetch", "-q", "--no-tags", "origin", f"+refs/heads/{base}:{ref}", cwd=root)
        why = (f.stderr.strip().splitlines() or ["not served"])[-1]
    except subprocess.TimeoutExpired:
        f, why = None, "git fetch timed out"
    if f is None or f.returncode != 0:
        print(f"precheck: cannot fetch origin/{base} ({why})", file=sys.stderr)
        return None
    r = git("rev-parse", "--verify", "-q", f"{commit}^{{commit}}", cwd=root)
    sha = r.stdout.strip()
    if r.returncode != 0 or not sha:
        print(f"precheck: no commit {commit!r} here, after fetching origin/{base}", file=sys.stderr)
        return None
    if git("merge-base", "--is-ancestor", sha, ref, cwd=root).returncode != 0:
        print(f"precheck: {sha[:7]} is not on origin/{base} — --commit checks the default branch; "
              "a PR's head is checked by --pr (cadence.md §4.12.7)", file=sys.stderr)
        return None
    return sha


def fetch_base(root: str, base: str | None, sha: str) -> tuple[str, str] | str:
    """TD-331: (the PR's base branch as a ref just fetched from origin, its merge-base with the head), else why not."""
    if not base:
        return "the forge names no base branch"
    ref = f"refs/remotes/origin/{base}"
    try:
        f = git("fetch", "-q", "--no-tags", "origin", f"+refs/heads/{base}:{ref}", cwd=root)
        if f.returncode != 0:
            return (f.stderr.strip().splitlines() or ["not served"])[-1]
        merge_base = git("merge-base", ref, sha, cwd=root).stdout.strip()
    except subprocess.TimeoutExpired:
        return "git timed out"
    return (ref, merge_base) if merge_base else f"it has no commit in common with {sha[:7]}"


def takes_lint_set(files: list[tuple[str, dict]]) -> bool:
    """Whether [lint] names a set, or cannot be read, which lint.py then fails."""
    try:
        lint = C.lint_settings(files)
    except C.ConfigError:
        return True
    return lint is not None and lint["set"] != "none"


def changed_files(root: str, ref: str, sha: str) -> list[str] | None:
    """TD-155: the paths the PR changes — ``<ref>...<sha>``, renames as their two paths; None when
    that cannot be read."""
    try:
        d = git("diff", "--name-only", "--no-renames", "-z", f"{ref}...{sha}", cwd=root)
    except subprocess.TimeoutExpired:
        return None
    return [p for p in d.stdout.split("\0") if p] if d.returncode == 0 else None


def narrow(entries: list[tuple[list[str], str]], paths: list[str] | None) -> tuple[list[str], str] | None:
    """The first [precheck-paths] entry whose globs cover every path; None when none does, or
    there is nothing to cover (an empty or unreadable diff takes the full command)."""
    if not paths:
        return None
    for globs, cmd in entries:
        if all(any(fnmatch.fnmatchcase(p, g) for g in globs) for p in paths):
            return globs, cmd
    return None


def read_head(fg: F.GitHub | F.GitLab, n: int, root: str, fork_ok: bool = False) -> tuple[dict, str] | int:
    """(the PR, its head sha) once that head is fetched from origin, else the exit code, having
    said why. A fork's head, or one the forge does not say is not a fork's, is refused before it
    is fetched unless `fork_ok` (TD-207)."""
    try:
        pr = fg.pr(n)
    except F.ForgeUnreadable as e:
        print(f"precheck: cannot read PR {n}: {e}", file=sys.stderr)
        return 2
    sha = pr.get("head_sha")
    if pr.get("state") != "open" or not sha:
        print(f"precheck: PR {n} is {pr.get('state') or 'unreadable'} — only an open PR's head is checked",
              file=sys.stderr)
        return 2
    if pr.get("cross_repo") is not False and not fork_ok:
        what = ("is a fork's" if pr.get("cross_repo") else
                "may be a fork's (the forge did not say whether it is)")
        print(f"precheck: PR {n}'s head {sha[:7]} {what} — its commands would run on this machine "
              "with your credentials, and nothing ran. Read its diff and see the forge's CI green on "
              "it first; then the person runs it with --fork-ok (cadence.md §4.12.3)",
              file=sys.stderr)
        return 2
    try:
        f = git("fetch", "-q", "origin", fg.head_ref(n), cwd=root)
        have = f.returncode == 0 and git("cat-file", "-e", f"{sha}^{{commit}}", cwd=root).returncode == 0
        why = (f.stderr.strip().splitlines() or ["not served"])[-1]
    except subprocess.TimeoutExpired:
        have, why = False, "git fetch timed out"
    if not have:
        print(f"precheck: cannot fetch PR {n}'s head {sha[:7]} from origin ({why})", file=sys.stderr)
        return 2
    return pr, sha


def overtaken(fg: F.GitHub | F.GitLab, n: int, sha: str) -> str | None:
    """TD-357: why PR ``n``'s head ``sha``, read before the wait for a suite slot, is no longer worth a run:
    the PR has another head, or is not open. None when it is as it was, or cannot be read (said here).
    Not read_head(): that refuses a PR it cannot read, and fetches."""
    try:
        pr = fg.pr(n)
        state, now = pr.get("state"), pr.get("head_sha")
        why = None if state and now else "the forge gave no state or no head"
    except F.ForgeUnreadable as e:
        state, now, why = None, None, str(e)
    if why:
        print(f"precheck: cannot read PR {n} again after the wait ({why}) — going on with {sha}",
              file=sys.stderr, flush=True)
        return None
    if state != "open":
        return f"PR {n} is {state} since this run began waiting — nothing ran, and there is nothing to run again (cadence.md §4.12.4)"
    if now != sha:
        return (f"PR {n}'s head moved from {sha} to {now} while this run waited — nothing ran. "
                "Run it again on the new head (cadence.md §4.12.4)")
    return None


REUSE_LOOK = 100   # TD-245: the most commits of each local list (the PR's own, each reflog) searched for a twin


def _shas(r: subprocess.CompletedProcess) -> list[str]:
    return [ln.strip() for ln in r.stdout.splitlines() if ln.strip()] if r.returncode == 0 else []


def cmd_tag(cmd: str) -> str:
    """TD-245: the command's mark in a passing description, `[cmd <12 hex>]`, before the `: ` so a forge's cut
    (140 characters on GitHub) never reaches it — the command's own text may be cut, its mark is not."""
    return f"[cmd {hashlib.sha256(cmd.encode('utf-8')).hexdigest()[:12]}]"


def base_tag(merge_base: str) -> str:
    """TD-331: the mark of what the head was compared with, `[base <12 hex>]`, just before the command's."""
    return f"[base {merge_base[:12]}]"


TAGS_RE = re.compile(r" (\[base [0-9a-f]{12}\] \[cmd [0-9a-f]{12}\]): ")
NOTE_RE = re.compile(r"lint-change \+\d+ -\d+ fn \d+")   # what lint.py writes where a commit has a `Lint-change:` trailer
LINT_MARK_RE = re.compile(rf" (\[{NOTE_RE.pattern}\])(?= \[base [0-9a-f]{{12}}\] \[cmd )")   # check_cadence.py's ci row reads it too


def lint_mark(desc: str | None) -> str:
    """The `[lint-change +<a> -<r> fn <m>]` mark of a passing description (TD-331), "" with none."""
    m = LINT_MARK_RE.search(desc or "")
    return m[1] if m else ""


def read_note(path: Path) -> str:
    """The line the command left in CADENCE_PRECHECK_NOTE, as a mark; "" with none. The command is the PR's code, so
    nothing but that one shape is taken."""
    try:
        with open(path, encoding="utf-8") as f:
            text = f.read(200).strip()
    except FileNotFoundError:
        return ""
    except (OSError, ValueError) as e:
        print(f"precheck: the command's note cannot be read: {e}", file=sys.stderr)
        return ""
    if NOTE_RE.fullmatch(text):
        return f"[{text}]"
    print("precheck: the command's note is not `lint-change +<a> -<r> fn <m>`, so it is left out", file=sys.stderr)
    return ""


def passed_for(desc: str | None, cmd: str, merge_base: str) -> bool:
    """Whether a passing `cadence/precheck` description is a pass of `cmd` against this merge-base (TD-245, TD-331): its
    marks are base_tag(merge_base) and cmd_tag(cmd). One with no such marks is never a match.
    A `--fork-ok` run's or a failure's description does not start `passed ` and is never a pass to reuse."""
    m = TAGS_RE.search(desc or "")
    return bool(m) and (desc or "").startswith("passed ") and m[1] == f"{base_tag(merge_base)} {cmd_tag(cmd)}"


def same_tree_pass(fg: F.GitHub | F.GitLab, root: str, pr: dict, sha: str, cmd: str, merge_base: str) -> tuple[str, str] | None:
    """TD-245: (an earlier head of this PR whose tree is the head's own, the description of the passing
    `cadence/precheck` it carries for this same command and merge-base), else None. The candidates are local: the PR's own
    commits (the head's ancestors not on its base) and every value this clone saw its branch take (the
    reflogs of origin's branch and of a local branch of that name, which keep a head a force-push replaced).
    Only an identical tree is a twin — `git rev-parse <c>^{tree}`, never a diff judged small — and only the
    forge's status on that commit is read as its verdict."""
    tree = git("rev-parse", f"{sha}^{{tree}}", cwd=root).stdout.strip()
    if not tree:
        return None
    head, base = pr.get("head") or "", pr.get("base") or ""
    seen: list[str] = []
    lists = [git("rev-list", f"--max-count={REUSE_LOOK}", sha, *([f"^origin/{base}"] if base else []), "--", cwd=root)]
    for ref in (f"refs/remotes/origin/{head}", f"refs/heads/{head}") if head else ():
        lists.append(git("reflog", "show", f"-n{REUSE_LOOK}", "--format=%H", ref, "--", cwd=root))
    for c in (c for r in lists for c in _shas(r)):
        if c != sha and c not in seen:
            seen.append(c)
    for c in seen:
        if git("rev-parse", f"{c}^{{tree}}", cwd=root).stdout.strip() != tree:
            continue
        try:
            sts = fg.named_status(c, CONTEXT)
        except F.ForgeUnreadable:
            continue   # an unreadable status is no pass
        for st in sts:
            if st.get("conclusion") == "success" and passed_for(st.get("description"), cmd, merge_base):
                return c, st.get("description") or ""
    return None


DRAIN = 5.0   # seconds the tee is given to read the rest once the command exits (TD-227)
PATHS_SUITE = "precheck-paths-suite"   # TD-328: on — a [precheck-paths] command takes a suite slot too
SUITE_MAX = 2700.0   # TD-305: a run holding a suite slot this long is ended (CADENCE_SUITE_MAX, seconds)


def repo_name(root: str) -> str:
    """The repo's name as its origin names it (a worktree's folder is no name), else the folder's."""
    url = git("remote", "get-url", "origin", cwd=root, timeout=10).stdout.strip().rstrip("/")
    name = re.split(r"[/:]", url)[-1].removesuffix(".git") if url else ""
    return name or Path(root).name


OOM_ADJ = "/proc/self/oom_score_adj"   # TD-307: the command's own, written in the child before exec


def oom_first() -> None:
    """Run in the command's child after fork, before exec (Popen's preexec_fn): raise its OOM score to
    the most, which the command and all it starts inherit, so a full machine's OOM killer ends a test
    worker before a person's session (TD-307). A run on a worker is raised there, not the ssh here
    (TD-417). Raising one's own score needs no privilege. A write that fails (no /proc, not Linux, read-only) is ignored: the command runs as it would have. No thread of
    this process is running at the fork (the tee starts after), so a Python preexec_fn is safe here."""
    try:
        fd = os.open(OOM_ADJ, os.O_WRONLY)
    except OSError:
        return
    try:
        os.write(fd, b"1000")
    except OSError:
        pass
    finally:
        os.close(fd)


DISK_TMP = "/var/tmp"   # TD-306: where a clean worktree goes by default — a disk file system, never a tmpfs


def tree_dir() -> tuple[str, str | None]:
    """Where this run's clean worktree is made, and why not the default when it is not (TD-306).

    `CADENCE_PRECHECK_DIR` when set; else `/var/tmp/agent-cadence-<uid>`, this user's own directory on
    disk, made 0700. A worktree and the `.venv` the command builds in it are hundreds of megabytes
    for minutes; written to a tmpfs `/tmp` they are memory charged to whoever runs the precheck, which
    on a machine whose sessions share one memory limit is the sessions' own. `tempfile.gettempdir()`,
    the place before, is kept as the fallback when the directory cannot be made or is not this user's."""
    if v := os.environ.get("CADENCE_PRECHECK_DIR"):
        try:
            os.makedirs(v, mode=0o700, exist_ok=True)
        except OSError as e:
            return tempfile.gettempdir(), f"CADENCE_PRECHECK_DIR {v}: {e.strerror or e}"
        return v, None
    d = os.path.join(DISK_TMP, f"agent-cadence-{os.getuid()}")
    try:
        os.makedirs(d, mode=0o700, exist_ok=True)
        st = os.lstat(d)
        if not stat.S_ISDIR(st.st_mode) or st.st_uid != os.getuid():
            return tempfile.gettempdir(), f"{d} is not this user's own directory"
        if st.st_mode & 0o077:   # one made before, or by hand, more open: made this user's alone
            os.chmod(d, 0o700)
    except OSError as e:
        return tempfile.gettempdir(), f"{d}: {e.strerror or e}"
    return d, None


def suite_max() -> float:
    try:
        v = float(os.environ.get("CADENCE_SUITE_MAX", SUITE_MAX))
    except ValueError:
        return SUITE_MAX
    return v if v > 0 else SUITE_MAX
ANSI_RE = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")
PYTEST_FAILED_RE = re.compile(r"(?:FAILED|ERROR) (\S+?(?:\[[^\]]*\])?)(?: - .*)?$")   # pytest's short test summary
SUITES_FAILED_RE = re.compile(r"FAILED: (.+)$")                        # run_tests.sh's last line


def failed_names(line: str) -> list[str]:
    """The failing tests one output line names (TD-227): pytest's short-summary ``FAILED <nodeid>`` (and
    ``ERROR <nodeid>``), or ``run_tests.sh``'s ``FAILED: <suite> …`` — its skip line read as one name.
    Any other line names none, so a command of another kind records nothing extra. A name is one line of
    printable text (TD-303): a control character or a line break a reader would split on reads as `\ufffd`."""
    line = "".join(c if c.isprintable() else "\ufffd" for c in ANSI_RE.sub("", line).strip())
    m = SUITES_FAILED_RE.fullmatch(line)
    if m:
        rest = m.group(1).strip()
        return [rest.split(" — ")[0]] if re.match(r"\d+ skip", rest) else rest.split()
    m = PYTEST_FAILED_RE.fullmatch(line)
    # a node id is a path: `tests/x.py` or `…::test_a[p]`, never a bare word (`ERROR retrying`)
    return [m.group(1)] if m and ("::" in m.group(1) or m.group(1).endswith(".py")) else []


def red_desc(head: str, names: list[str], cmd: str, limit: int) -> tuple[str, bool]:
    """(a red status's description, whether it names every failing test whole) within the forge's ``limit``
    (TD-303): ``<head><names>; <cmd>``, where the forge's cut falls on the command, when every name survives
    that cut; else ``<head><the names that fit>, +N more``, each name a whole id, and a comment holds them all."""
    named = ", ".join(names)
    full = f"{head}{named}; {cmd}" if names else head + cmd
    if not names or len(full) <= limit or len(f"{head}{named};") < limit:   # fit() keeps limit - 1 and its `…`
        return full, True
    room = limit - len(f"+{len(names)} more")
    shown = ""
    left = len(names)
    for n in names:
        if len(f"{head}{shown}{n}, ") <= room:
            shown += f"{n}, "
            left -= 1
    return f"{F.fit(head, room)}{shown}+{left} more", False


PART_BYTES = 50000   # a comment's names: under GitHub's 65536 characters and one argv's 128 KiB


def comment_parts(sha: str, rc: int, names: list[str], cmd: str) -> list[str]:
    """The comment(s) holding every failing name of a red run (TD-303), each a whole one but for its link to
    the next. Parity (cadence.md §4.12.10): a reader finds the first line and reads the first fenced block. The
    names are the tested code's words, so each line starts `- ` inside a fence longer than any backtick run
    in it: no name mentions an account, and none is read as a `cadence-review:` line."""
    groups: list[list[str]] = [[]]
    size = 0
    for n in names:
        k = len(n.encode("utf-8", "replace")) + 3
        if groups[-1] and size + k > PART_BYTES:
            groups.append([])
            size = 0
        groups[-1].append(n)
        size += k

    def fence(text: str, kind: str = "") -> str:
        ticks = "`" * max(3, 1 + max(map(len, re.findall("`+", text)), default=0))
        return f"{ticks}{kind}\n{text}\n{ticks}"
    out = []
    for i, g in enumerate(groups, 1):
        part = f", part {i} of {len(groups)}" if len(groups) > 1 else ""
        body = (f"<!-- {CONTEXT} {sha} -->\n`{CONTEXT}` failed on {sha} (exit {rc}): {len(names)} failing "
                f"test(s){part}.\n\n" + fence("\n".join(f"- {n}" for n in g), "text"))
        if i == 1:
            body += "\n\nThe command:\n\n" + fence(cmd, "sh")
        out.append(body)
    return out


def post_names(fg: F.GitHub | F.GitLab, n: int | None, sha: str, parts: list[str]) -> str:
    """Post the parts on PR ``n`` (on the commit when None), last first so each links to the next; the
    first one's URL, which the status links to."""
    url = ""
    for body in reversed(parts):
        if url:
            body += f"\n\nContinued: {url}"
        url = fg.post_commit_comment(sha, body) if n is None else fg.post_pr_comment(n, body)
    return url


def _parse(argv: list[str] | None) -> argparse.Namespace:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    which = ap.add_mutually_exclusive_group(required=True)
    which.add_argument("--pr", type=int)
    which.add_argument("--commit", metavar="SHA", help="a commit of origin's default branch")
    ap.add_argument("--no-record", action="store_true", help="run it, record no status")
    ap.add_argument("--expect", metavar="SHA", help="with --pr: the head you just pushed; refuse any other")
    ap.add_argument("--no-reuse", action="store_true",
                    help="with --pr: run the command even when an earlier head of the PR with this tree passed (TD-245)")
    ap.add_argument("--fork-ok", action="store_true",
                    help="with --pr: run a fork's PR (refused without it) — the person's, after reading the diff")
    a = ap.parse_args(argv)
    if a.pr is None:
        for flag, given in (("--expect", a.expect is not None), ("--fork-ok", a.fork_ok), ("--no-reuse", a.no_reuse)):
            if given:
                ap.error(f"{flag} goes with --pr")
    return a


class _Ended(Exception):
    """The precheck ends before its command runs, having said why; `rc` is its exit code."""

    def __init__(self, rc: int, why: str | None = None) -> None:
        super().__init__(why)
        self.rc = rc
        if why:
            print(f"precheck: {why}", file=sys.stderr)


@dataclass
class _Job:
    """What is to be run: the commit, the command, and the pull request it is held against, where there is one."""
    a: argparse.Namespace
    root: str
    cmd: str
    entries: list[tuple[list[str], str]]   # [precheck-paths]
    paths_suite: bool   # TD-328: a [precheck-paths] command takes a suite slot too
    linted: bool
    what: str = "commit"
    sha: str = ""
    fg: F.GitHub | F.GitLab | None = None   # asked only to record: None for a --no-record trial of a commit
    fork: bool = False
    based: tuple[str, str] | None = None   # TD-331: the PR's base branch, fetched, and the merge-base
    narrowed: bool = False   # TD-328: a [precheck-paths] command runs in place of `precheck`


def _job(a: argparse.Namespace) -> _Job:
    """The job the options and the repo's settings name, its commit not looked up yet. Raises _Ended."""
    root = C.repo_root(".")
    if not root:
        raise _Ended(2, "not in a git repository")
    try:
        files = C.sources(root)
        cmd, _ = C.resolve("precheck", files)
        entries = C.precheck_paths(files)
        paths_suite, _ = C.resolve(PATHS_SUITE, files)
        linted = takes_lint_set(files)
    except C.ConfigError as e:
        raise _Ended(2, str(e)) from e
    if not cmd:
        print("precheck: no `precheck` in docs/cadence.toml — nothing to run; set it to the repo's checks (cadence.md §4.12.11)")
        raise _Ended(2)
    # resolve() typed cmd object; a repo key is a checked non-empty string
    return _Job(a, root, str(cmd), entries, str(paths_suite or "off").strip().lower() == "on", linted)


def _find_commit(job: _Job) -> None:
    sha = on_default(job.root, job.a.commit)
    if sha is None:
        raise _Ended(2)
    job.sha = sha
    if not job.a.no_record:
        try:
            job.fg = F.backend(job.root)
        except F.ForgeUnreadable as e:
            raise _Ended(2, f"cannot read the forge: {e}") from e


def _settled_head(fg: F.GitHub | F.GitLab, a: argparse.Namespace, root: str) -> tuple[dict, str]:
    """(the PR, its head) once the forge's head is the commit expected. Raises _Ended.
    TD-186: the forge's head lags a push by seconds, and a precheck started in the same breath
    would test and pass the previous head. Re-read until the head is the commit we expect."""
    try:
        expect = None if a.expect is None else F.expected_head(root, a.expect)
        wait = F.head_wait()
    except ValueError as e:
        raise _Ended(2, str(e)) from e
    end = time.monotonic() + wait
    while True:
        got = read_head(fg, a.pr, root, a.fork_ok)
        if isinstance(got, int):
            raise _Ended(got)
        pr, sha = got
        if expect is not None:
            lag = None if F.head_is(sha, expect) else ("--expect", expect)
        else:
            lag = F.head_lag(root, pr)
        if lag is None:
            return pr, sha
        if time.monotonic() >= end:
            raise _Ended(2, f"PR {a.pr}'s head on the forge is {sha}, but {lag[0]} is {lag[1]} — "
                            f"the PR has not caught up with that commit after {wait:.0f}s (a push it has not "
                            "seen, one never made, or a later push); nothing ran. Run it again once they agree (cadence.md §4.12.2)")
        time.sleep(F.head_pause(wait))


def _narrow_job(job: _Job) -> None:
    """Give the job its [precheck-paths] command where one covers every file the PR changes."""
    paths = changed_files(job.root, job.based[0], job.sha) if job.based else None
    hit = narrow(job.entries, paths)
    if hit and paths:   # narrow() covers no path with nothing
        job.cmd, job.narrowed = hit[1], True
        print(f"precheck: every file PR {job.a.pr} changes ({len(paths)}) matches "
              f"[precheck-paths] \"{' '.join(hit[0])}\" — its command runs, not `precheck`")
    elif paths is None:
        print(f"precheck: cannot read PR {job.a.pr}'s changed files — the full `precheck` runs")


def _find_pr(job: _Job) -> dict:
    """Look up the job's PR: its head, its base and the command its files take. The PR as the forge gives it. Raises _Ended."""
    a = job.a
    try:
        job.fg = fg = F.backend(job.root)
    except F.ForgeUnreadable as e:
        raise _Ended(2, f"cannot read PR {a.pr}: {e}") from e
    pr, job.sha = _settled_head(fg, a, job.root)
    job.fork = pr.get("cross_repo") is not False   # only --fork-ok gets here with one
    job.what = f"PR {a.pr}" + (" (a fork's head, run under --fork-ok)" if job.fork else "")
    got_base = fetch_base(job.root, pr.get("base"), job.sha)
    if isinstance(got_base, tuple):
        job.based = got_base
    elif job.linted:
        raise _Ended(2, f"cannot read PR {a.pr}'s base branch {pr.get('base')!r} from origin ({got_base}), and the lint set "
                        "this repo takes is held against it — nothing ran; run it again (cadence.md §4.12.13)")
    if job.entries:
        _narrow_job(job)
    return pr


def _record_twin(job: _Job, pr: dict) -> bool:
    """TD-245: whether a head whose tree an earlier head of this PR already passed with this command was recorded
    passing on that pass, never run again; a trial (--no-record) and a fork's head always run. Raises _Ended."""
    if job.a.no_reuse or job.a.no_record or job.fork or not job.based or job.fg is None:
        return False
    sha, cmd, based = job.sha, job.cmd, job.based
    twin = same_tree_pass(job.fg, job.root, pr, sha, cmd, based[1])
    if not twin:
        return False
    host, mark = C.host_name(job.root), lint_mark(twin[1])
    desc = (f"passed (same tree as {twin[0][:7]}){f' on {host}' if host else ''}{f' {mark}' if mark else ''} "
            f"{base_tag(based[1])} {cmd_tag(cmd)}: {cmd}")
    print(f"precheck: {job.what} at {sha[:7]} has the tree of {twin[0][:7]}, whose {CONTEXT} passed "
          f"({twin[1]}) — recorded passing without running it (TD-245; --no-reuse runs it)")
    try:
        job.fg.set_status(sha, True, CONTEXT, desc)
    except F.ForgeUnreadable as e:
        raise _Ended(3, f"the {CONTEXT} status could not be recorded on {sha[:7]}: {e}") from e
    print(f"precheck: passed (same tree as {twin[0]}), on {sha}")
    print(f"precheck: recorded {CONTEXT} = success on {sha}")
    return True


def _kill_group(p: subprocess.Popen[bytes]) -> None:
    try:
        os.killpg(p.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass


def _stopped(e: BaseException) -> bool:
    return isinstance(e, (SystemExit, KeyboardInterrupt))


class _Run:
    """One run of a job's command, from the wait for a suite slot to the removal of its clean worktree, and how it ended."""

    def __init__(self, job: _Job) -> None:
        self.job = job
        # TD-210: a stop becomes an exit, so execute()'s `finally` removes the worktree; a signal the caller
        # already ignores (`nohup`) stays ignored, and each is restored as it was once the worktree is gone
        self.stops = Stops()
        self.saved = {sig: signal.getsignal(sig) for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT)}
        for sig, was in self.saved.items():
            if was is not signal.SIG_IGN:
                signal.signal(sig, self.stops)
        # TD-328: a [precheck-paths] command is no suite unless the repo says its docs-only command runs tests
        self.counted = not job.narrowed or job.paths_suite
        # TD-360: what the run used, one line beside the slots when it ends; it never raises and changes no verdict
        self.use = S.Use(job.what if job.a.commit is None else "main", repo_name(job.root), commit=job.sha, cmd=cmd_tag(job.cmd),
                         scope="docs-only" if job.narrowed else "full")
        self.ended: str | None = "not-run"
        self.slot: S.Slot | W.Held | None = None
        self.far: W.Held | None = None   # TD-401: the slot, where it is a worker's: the clean worktree is made there
        self.lost = False   # TD-401: a worker's run that gave no verdict
        self.said: dict | None = None   # what one that did said
        self.timed_out = False
        self.rc = 1
        self.took = 0.0
        self.mark = ""
        self.failures: list[str] = []

    def _restore_signals(self) -> None:
        for sig, was in self.saved.items():
            signal.signal(sig, was)

    def prepare(self, since: float | None) -> bool:
        """Wait for a slot and make the directory of the clean worktree; False, having said why, when the run is no longer wanted."""
        try:
            self._take_slot(since)
            if self._overtaken():
                return False
            self._make_dir()
        except BaseException as e:   # stopped, or no clean worktree to be made: it waited and ran nothing
            self.use.finish("stopped" if _stopped(e) else self.ended)
            raise
        return True

    def _take_slot(self, since: float | None) -> None:
        """TD-305: the command is a full suite, and at most N run at a time on this machine; the wait comes first,
        before the clean worktree is made, and is said on stderr at once and each minute (suite_slot.py)."""
        if not self.counted:
            print(f"precheck: a [precheck-paths] command takes no suite slot ({PATHS_SUITE} is not on)",
                  file=sys.stderr, flush=True)
            return
        what, repo = self.use.rec["what"], self.use.rec["repo"] or ""
        try:
            # TD-401: a fork's code was let run on this machine alone. TD-419: a docs-only command reads what only this
            # machine has (`ledger.py --check` looks up other repos' entries in their clones), so on a worker it checks less
            pool = W.Pool(repo) if not self.job.fork and not self.job.narrowed else None
            self.slot = S.take(what, repo=repo, use=self.use, pool=pool, since=since)
        except OSError as e:   # a slot file that cannot be opened or written: the run is never stopped by its count
            print(f"precheck: suite slot: {e} — this suite runs uncounted", file=sys.stderr, flush=True)
        self.far = self.slot if isinstance(self.slot, W.Held) else None

    def _overtaken(self) -> bool:
        """TD-357: after a wait for the slot, whether the PR's head, read before it, was replaced: a run on a commit since
        replaced would only hold the slot, so it is given back, and why is said."""
        job, slot = self.job, self.slot
        if slot is None or slot.waited < 1:
            return False
        print(f"precheck: took suite slot {slot.n} after waiting {slot.waited:.0f}s", file=sys.stderr, flush=True)
        gone = overtaken(job.fg, job.a.pr, job.sha) if job.a.pr is not None and job.fg is not None else None
        if not gone:
            return False
        slot.release()
        self.use.finish(self.ended)
        self._restore_signals()
        print(f"precheck: {gone}", file=sys.stderr)
        return True

    def _make_dir(self) -> None:
        """Make the directory that holds the clean worktree, and remove those an earlier run left.
        TD-223: a SIGKILL skips every `finally`, so this user's clean worktrees older than a day are
        leftovers: removed here, and the clone's entries for them pruned."""
        base, why = tree_dir()
        if why:
            print(f"precheck: {why} — the clean worktree goes in {base}", file=sys.stderr)
        # the temp directory too: a run before TD-306 made its worktree there
        stale = [x for d in dict.fromkeys((base, tempfile.gettempdir())) for x in T.reap(d, ("precheck-*",))[0]]
        if stale:
            git("worktree", "prune", cwd=self.job.root)
            print(f"precheck: removed {len(stale)} clean worktree(s) older than a day that an earlier run left",
                  file=sys.stderr)
        prefix = f"precheck-{self.job.a.pr if self.job.a.commit is None else self.job.sha[:7]}-"
        try:
            self.tmp = tempfile.mkdtemp(prefix=prefix, dir=base)
        except OSError as e:   # a directory that cannot take one: the temp directory, as before TD-306
            print(f"precheck: cannot make the clean worktree in {base}: {e.strerror or e} — it goes in "
                  f"{tempfile.gettempdir()}", file=sys.stderr)
            self.tmp = tempfile.mkdtemp(prefix=prefix)
        self.wt, self.note, self.result = Path(self.tmp) / "head", Path(self.tmp) / "note", Path(self.tmp) / "result"

    def execute(self) -> bool:
        """Run the command in a clean worktree at the commit, and remove that; False, having said why, when there is no worktree."""
        try:
            if not self._check_out():
                return False
            self._command()
        except (SystemExit, KeyboardInterrupt):
            self.ended = "stopped"
            self.use.end(self.ended)   # before the cleanup below, which is no part of the run
            raise
        finally:
            self.stops.ending = True   # first: a second signal must not cut the cleanup short
            self._clean_up()
        return True

    def _check_out(self) -> bool:
        if self.far is not None:
            return True
        w = git("worktree", "add", "-q", "--detach", str(self.wt), self.job.sha, cwd=self.job.root)
        if w.returncode != 0:
            print(f"precheck: cannot make a worktree at {self.job.sha[:7]}: {w.stderr.strip()}", file=sys.stderr)
        return w.returncode == 0

    def _env(self) -> dict[str, str]:
        """The command's environment. The launcher's CADENCE_REPO_ROOT names the checkout this ran from, not the clean worktree: a
        suite that inherits it reads the live checkout in place of its fixtures (agent-cadence's own did);
        and an outer precheck's PR is not this one (TD-331).
        A run on a worker gets none of this: suite_worker.py's RUN sets these variables again, so a new one goes in both."""
        job = self.job
        env = {k: v for k, v in os.environ.items() if k not in ("CADENCE_REPO_ROOT", "CADENCE_PR_BASE", "CADENCE_PR_HEAD", "CADENCE_PRECHECK_NOTE")}
        if job.a.commit is None:
            env.update(CADENCE_PR_HEAD=job.sha, CADENCE_PRECHECK_NOTE=str(self.note), **({"CADENCE_PR_BASE": job.based[0]} if job.based else {}))
        if self.slot is not None:   # a suite run inside this one takes no second slot
            env.update(self.slot.env())
        return env

    def _command(self) -> None:
        """Run the command to its end, its bound or a stop, and take in what it said.
        It has its own session, so a stop takes its whole process group with it, never leaving a
        grandchild (the suite, a `sleep`) running in a worktree that is about to be removed."""
        job, far = self.job, self.far
        there = f" on worker {far.w['host']}" if far else ""
        print(f"precheck: {job.what} at {job.sha[:7]}{there}: {job.cmd}", flush=True)
        t0 = time.monotonic()
        env = self._env()
        bound = suite_max() if self.slot is not None else None
        run = ["bash", "-c", job.cmd] if far is None else \
            far.argv(job.root, job.sha, job.cmd, self.result, suite_max(), job.based, job.a.commit is None)
        self.use.start()   # before the command is: a stop may come before use.begin() (TD-413)
        # TD-449: from here a stop ends the command, whose process is bound before one can be raised
        p: subprocess.Popen[bytes] | None = None
        try:
            with stops_held():
                try:
                    # TD-227: its output is teed (stderr merged in, every byte still printed) so a red status can
                    # name the failing tests; TD-307: it asks the OOM killer to take it first (oom_first)
                    p = subprocess.Popen(run, cwd=self.wt if far is None else self.tmp, env=env, stdin=subprocess.DEVNULL, start_new_session=True,
                                         preexec_fn=oom_first if far is None else None,   # a worker's run is an ssh here: ending it frees nothing (TD-417)
                                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
                except Exception:
                    self.use.unstart()
                    raise
            self.ended = None   # until it is known: an error of this program's own is no verdict
            reader = threading.Thread(target=self._tee, args=(p.stdout,), daemon=True)
            reader.start()
            self.use.begin(p.pid)
            self._wait(p, bound)
            self._take_end()
            reader.join(DRAIN)
            if reader.is_alive():   # a grandchild still holds the output open: the command is over, so it goes
                _kill_group(p)
                reader.join(DRAIN)
        except BaseException as e:
            self.stops.ending = True   # first: no later stop comes between here and the kill (TD-468)
            if p is None:   # it could not be started
                raise
            _kill_group(p)
            p.wait()
            self.use.end("stopped" if _stopped(e) else None)   # before the cleanup in execute()
            raise
        self.took = time.monotonic() - t0
        if self.said and self.said["note"]:
            self.note.write_text(self.said["note"], encoding="utf-8")
        self.mark = read_note(self.note) if self.rc == 0 else ""

    def _tee(self, pipe: IO[bytes]) -> None:
        """Print the command's output as it comes, and keep the failing tests it names."""
        out = sys.stdout.buffer
        for raw in iter(pipe.readline, b""):
            if out is not None:
                try:
                    out.write(raw)
                    out.flush()
                except OSError:   # our stdout closed (`| head`): keep draining, so the command never blocks
                    out = None
            try:
                self.failures.extend(failed_names(raw.decode("utf-8", errors="replace")))
            except Exception as e:   # noqa: BLE001 — a name we cannot read never stops the drain: the red status says so
                self.failures.insert(0, f"(an output line not read: {type(e).__name__})")   # first, so that no long list hides it

    def _wait(self, p: subprocess.Popen[bytes], bound: float | None) -> None:
        try:
            self.rc = p.wait(timeout=bound)
        except subprocess.TimeoutExpired as late:   # TD-305: a slot is never held for good
            self.timed_out = True
            self.use.look()   # the last sight of what the kill below ends
            span = f"{late.timeout / 60:.0f}-minute" if late.timeout >= 60 else f"{late.timeout:.0f}-second"
            print(f"precheck: ended at the {span} bound on a suite slot "
                  "(CADENCE_SUITE_MAX, seconds: raise it for a longer suite); nothing is recorded (cadence.md §4.12.4)", file=sys.stderr, flush=True)
            _kill_group(p)
            p.wait()
            self.rc = 124

    def _take_end(self) -> None:
        """How the command ended, from its exit code or, on a worker, from the result it left; written to the use line."""
        far = self.far
        if far is not None and not self.timed_out:
            self.said = W.read_result(self.result)
            self.lost = self.said is None
            self.rc = self.said["rc"] if self.said else 1
        self.ended = "bound" if self.timed_out else None if self.lost else "passed" if self.rc == 0 else "failed"
        self.use.end(self.ended)
        if far is not None:   # what was measured here is the ssh's
            said = self.said
            self.use.rec.update(cpu_s=round(said["cpu_s"], 1) if said else None, peak_mem=said["peak_mem"] if said else None,
                                mem_by="cgroup" if said else None, cores=far.w["cpus"], worker=far.w["host"])

    def _clean_up(self) -> None:
        """Remove the clean worktree, free the slot and put the signals back. The caller has set `stops.ending`."""
        root = self.job.root
        for sig in self.saved:   # ignored too, so that the cleanup's own commands ignore a Ctrl-C
            signal.signal(sig, signal.SIG_IGN)
        if self.far is not None and self.said is None:   # stopped, out of time or cut off: the suite may be running there still
            self.far.stop()
        if self.wt.exists():
            git("worktree", "remove", "--force", str(self.wt), cwd=root)
        # stopped inside `git worktree add`, or a remove that gave up on a read-only directory the
        # command left (TD-223): the tree goes writable-first, then the clone's entry is dropped
        if not T.force_rmtree(self.tmp):
            print(f"precheck: could not remove the clean worktree {self.tmp} — remove it by hand", file=sys.stderr)
        git("worktree", "prune", cwd=root)
        if self.slot is not None:
            self.slot.release()
        self._restore_signals()
        self.use.finish(self.ended)   # it may wait for another run's write, so a stop must count again


def _names_url(job: _Job, fg: F.GitHub | F.GitLab, rc: int, names: list[str]) -> str | None:
    """TD-303: the comment holding the failing names the status has no room for, whole, to link from it; None when it could not be posted."""
    try:
        url = post_names(fg, job.a.pr, job.sha, comment_parts(job.sha, rc, names, job.cmd))
    except F.ForgeUnreadable as e:
        print(f"precheck: the {len(names)} failing tests do not fit in the status, and their comment could "
              f"not be posted ({e}) — the status is recorded without it", file=sys.stderr)
        return None
    print(f"precheck: all {len(names)} failing tests are listed at {url}")
    return url


def _description(job: _Job, run: _Run, names: list[str], limit: int) -> tuple[str, bool]:
    """red_desc()'s pair for the run's status."""
    ok = run.rc == 0
    # $CADENCE_HOST, else host-alias, else no host: never the machine's own name (TD-240); a worker's is its `name`
    host = C.host_name(job.root) if run.far is None else run.far.w["name"]
    # TD-245, TD-331: a pass names its command, its merge-base and its lint change past any cut; a failure keeps its room
    tag = "".join(f" {t}" for t in (run.mark, base_tag(job.based[1]) if job.based else "", cmd_tag(job.cmd)) if t) if ok else ""
    head = f"{'passed' if ok else f'exit {run.rc}'} in {run.took:.0f}s{f' on {host}' if host else ''}{tag}: "
    if job.fork:
        head = f"--fork-ok, a fork's head: {head}"
    return red_desc(head, names, job.cmd, limit)


def _record(job: _Job, run: _Run) -> int:
    """Say the run's verdict and record it as the commit's status; the exit code."""
    ok, sha, fg = run.rc == 0, job.sha, job.fg
    verdict = "passed" if ok else f"failed (exit {run.rc})"
    print(f"precheck: {verdict} in {run.took:.0f}s, on {sha}")
    if job.a.no_record or fg is None:   # fg is None only under --no-record
        return 0 if ok else 1
    names = [] if ok else list(dict.fromkeys(run.failures))
    desc, whole = _description(job, run, names, fg.STATUS_LIMIT)
    url = None if whole else _names_url(job, fg, run.rc, names)
    try:
        fg.set_status(sha, ok, CONTEXT, desc, url)
    except F.ForgeUnreadable as e:
        print(f"precheck: {verdict}, but the {CONTEXT} status could not be recorded on {sha[:7]}: {e}",
              file=sys.stderr)
        return 3 if ok else 1
    print(f"precheck: recorded {CONTEXT} = {'success' if ok else 'failure'} on {sha}")
    return 0 if ok else 1


def main(argv: list[str] | None = None, since: float | None = None) -> int:
    a = _parse(argv)
    try:
        job = _job(a)
        if a.commit is not None:
            _find_commit(job)
        elif _record_twin(job, _find_pr(job)):
            return 0
    except _Ended as e:
        return e.rc
    run = _Run(job)
    if not run.prepare(since) or not run.execute():
        return 2
    if run.timed_out:
        return 124
    if run.lost and run.far is not None:
        print(f"precheck: worker {run.far.w['host']} gave no verdict after {run.took:.0f}s — nothing is recorded from it, and the run "
              "starts again on this machine (cadence.md §4.12.16)", file=sys.stderr, flush=True)
        os.environ[W.ENV_OFF] = "off"   # for this process alone: the second run is this machine's
        return main(argv, since=run.far.since)   # in its old place in the line
    return _record(job, run)


if __name__ == "__main__":
    sys.exit(main())
