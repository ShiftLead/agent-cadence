#!/usr/bin/env python3
"""The launcher's words (TD-129): what `agent-cadence <word>` does, pinned with the tree it is in.

The launcher (launcher/agent_cadence.py, installed per machine and frozen) resolves a repo's pin and
execs this file from the pinned tree with CADENCE_REPO_ROOT set to the repo's root. So every word
here is pinned like the rest of the payload, and a new word is a change to this file, never to
the launcher (docs/plans/2026-10-25-pinned-not-synced.md, *Decision* 3).

    agent-cadence words                 list the words
    agent-cadence run <script> [args…]  run files/scripts/<script> from the pinned tree (.py with
                                      this Python, .sh with bash, anything else as itself), from
                                      the directory the command was run in
    agent-cadence path [<name>]         print the pinned payload's absolute path, or that of a file
                                      in it: <name> relative to files/, else to files/docs/ —
                                      `agent-cadence path cadence.md` is the rules this repo runs
    agent-cadence rule [<number>…]      print a rule of the pinned cadence.md by its number (`rule 4.8`,
                                      `rule §2.9`), a section's rules (`rule 4`), or every section;
                                      files/scripts/cadence_rule.py, which a checkout with no launcher
                                      runs by its path (TD-318)
    agent-cadence lift TD-n --answer <label> [--by <person>]
                                      lift the person's decision gate on an entry, from a session they
                                      started and drive; a ShiftLead session that is not theirs is refused (files/scripts/lift.py, TD-340)
    agent-cadence hook session-start    the SessionStart runner (cadence_hooks.sh --session-start),
                                      the session's stdin passed through
    agent-cadence -C <home> hook session-start --serve <sibling>
                                      the same for a constellation's sibling: the home's pin, the
                                      hooks run in the sibling, the board read from the home
    agent-cadence hook <git-hook> [args…]
                                      a shipped git hook (files/scripts/git-hooks/<git-hook>)
    agent-cadence gc [--apply]          the cached trees no roster repo or worktree pins: listed,
                                      and with --apply removed
    agent-cadence bump [<tag|commit>]   the repo's pin: with no argument, the newer tags of its
                                      source; with one, move the pin there — the ref line and its
                                      tag comment alone — and print what the bump PR's body carries
    agent-cadence -C <clone> adopt [--person <name>] [--prefix <name>] <repo>
                                      adopt a NEW repo at this clone's HEAD: the missing SEED files and
                                      skill pointers, the [agent-cadence] pin, the git hook shims, the
                                      roster line — committed by nobody; <repo> is relative to <clone>
                                      like any -C (a synced repo moves by `sync.sh --pin <repo>`).
                                      The board it seeds names --person on its People: line, else the
                                      repo's `git config user.name` (TD-299); with neither it refuses.
                                      With --prefix that line is the ledger's, not the board's (TD-437).
                                      A repo whose ledger is at `Ledgerboard: 4` needs neither, and is
                                      seeded no board where it keeps none (TD-440).
                                      --prefix SL starts the ledger with a name of the repo's own, its
                                      entries SL-001 on in place of TD-001 (cadence.md §2.2, TD-358);
                                      refused where the repo has a ledger, which `ledger.py prefix` names

A script `run` finds its repo from the directory it is run in (git, from the cwd), or — the two
that found it from their own path — from CADENCE_REPO_ROOT. For `hook` the launcher reads the
main checkout's pin, so every worktree's hooks run alike; the hook still judges the checkout it
runs in. A hook this tree does not ship says so on stderr and exits 0; a shipped hook's own exit
code is kept (the pre-push guard's refusal must reach git). A launcher that cannot resolve at all
exits 2 before this file runs, so failing open on that is the shim's job (the next slice), with the
pre-push main guard kept inline
in the shim, *Decision* 6).

`adopt` runs from an agent-cadence clone, never through a target's pin (a repo with no pin resolves
nowhere): the clone must be clean and its HEAD on origin's default branch as last fetched, and the
pin names origin's URL and that commit, with the tag as a comment only when HEAD is exactly at one.
It refuses a repo that carries synced copies, an agent-cadence clone, and a repo whose own ledger or board the
pinned readers cannot read (TD-168: `ledger.py --check`, a shape they skip, a newer format major), and one whose
board, or ledger with --prefix, it would seed with no person to name (TD-299, TD-437: `--person`, else `git config user.name`;
never where a ledger already here is at `Ledgerboard: 4`, TD-440); it seeds what is missing
(sync.sh's SEED_FILES, less the repo's `[skip-seed]`, and the skill pointers, which are SEED
once pinned — *Decision* 5 — and lose their synced-file header), appends the pin under a header
written exactly `[agent-cadence]` (the form the shims and the SessionStart line detect), installs the
shims by the tree's install_git_hooks.sh, and registers the repo on the roster, last. It commits
nothing. It measures the repo with the recommended lint set (`lint.py --measure`, TD-335): the docs/cadence.toml it
seeds keeps its [lint] table live, with an empty record, where the set finds no code to read, and has it commented out
where there is code, an ESLint config counted as code (TD-334), the recommended tiers and `type-checker` in it; to a docs/cadence.toml that exists it adds none and prints the table. `adopt --migrate`, which only `sync.sh --pin <repo>` runs, is the migration (*Decision* 11):
the same, on a clean synced checkout, after retiring each synced copy that still matches its lock
hash (an edited one is kept, with a WARN) and the lock; it lists the repo's own files that name
`scripts/` and edits none of them. On a constellation's home (a `docs/nested-repos.txt`) it first reads each sibling's
`.claude/settings.json` (and `settings.local.json`) and refuses, changing nothing, while one calls
the home's `scripts/` (`../scripts/`, `../<dir>/scripts/`) or is not on disk to read — the siblings move first, in their
own PRs, then `--siblings-moved` lets it through with a WARN per sibling still found (TD-147).

`bump` checks the new pin before it writes it: a commit of the pinned source, on its default
branch, descending from the old pin (a rollback is a bump the person makes by hand), and run
through the launcher (it has launcher/INTERFACE). It edits the checkout it runs in — the pin
lines and nothing else, read back to prove it — names a lint set newer than the repo's, or the newest to a repo
with no [lint] (TD-335), and commits nothing: the bump is a PR like any
other, reviewed on its compare, never merged unread (*Decision* 7). Once the new pin is checked,
the bump is handed to the new pin's own words.py (TD-174): its tree is made in the cache and its
`bump <commit>` exec'd, so what a bump writes is always the target's, a fix to bump itself included.
"""
import os
import re
import shutil
import sys
import types
from dataclasses import dataclass
from pathlib import Path
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from ledgerboard import Board

TREE = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
PAYLOAD = os.path.join(TREE, "files")
V1_LEDGER = ("docs/technical_debt.md", "docs/technical_debt_archive.md")   # a one-file ledger, read but no longer seeded (TD-299)
LEDGER_README = "docs/ledger/README.md"   # the ledger seed: a split ledger's preamble (ledgerboard v2, TD-299)
BOARD_STUB, BOARD_README = "docs/user_attention.md", "docs/user_attention/README.md"   # one v3 board seed (TD-263)
LINT_RECORD = "docs/lint-baseline.json"   # parity: lint.py RECORD, the lint record a repo with no code starts with
INSTALL_LINE = ("clone agent-cadence at its latest tag, then run: "
                "install -m 755 launcher/agent_cadence.py ~/.local/bin/agent-cadence")


def fail(msg: str) -> int:
    print(f"agent-cadence: {msg}", file=sys.stderr)
    return 2


class Refused(Exception):
    """A step of a word cannot go on: the word says why through fail(), and exits 2."""


HELP = """\
agent-cadence words                 list the words
agent-cadence run <script> [args…]  run files/scripts/<script> from the pinned tree
agent-cadence path [<name>]         the pinned payload's path, or a file's in it (files/, then files/docs/)
agent-cadence rule [<number>…]      a rule of the pinned cadence.md by its number; a section's list; every section
agent-cadence lift TD-n --answer <label>  lift your decision gate, from your own session (a ShiftLead session that is not yours is refused)
agent-cadence hook session-start    the SessionStart runner
agent-cadence hook <git-hook> [args…]  a shipped git hook (fails open)
agent-cadence gc [--apply]          the cached trees nothing on the roster pins (--apply removes them)
agent-cadence bump [<tag|commit>]   the newer tags; with one, move the repo's pin there
agent-cadence -C <clone> adopt [--person <name>] [--prefix <name>] <repo>
                                    pin a NEW repo to the clone's HEAD: seeds, pin, hook shims, roster
                                    (--person: who its People: line names, else the repo's git config user.name;
                                    --prefix: its entries' own name in place of TD, SL for SL-001)"""


def w_words(args: list[str]) -> int:
    print(HELP)
    return 0


def w_run(args: list[str]) -> int:
    if not args:
        return fail("run needs a script (`agent-cadence run check_cadence.py --pr 12`)")
    name, rest = args[0], args[1:]
    if not name or "/" in name or name.startswith("."):
        return fail(f"run takes a script's name in files/scripts/, not a path: {name!r}")
    script = os.path.join(PAYLOAD, "scripts", name)
    if not os.path.isfile(script):
        return fail(f"no script {name} in {os.path.join(PAYLOAD, 'scripts')}")
    if name.endswith(".py"):
        argv = [sys.executable, script, *rest]
    elif name.endswith(".sh"):
        argv = ["bash", script, *rest]
    else:
        argv = [script, *rest]
    os.execvp(argv[0], argv)
    return 2   # not reached


def w_path(args: list[str]) -> int:
    if len(args) > 1:
        return fail("path takes at most one name")
    if not args:
        print(PAYLOAD)
        return 0
    name = args[0]
    if os.path.isabs(name) or ".." in name.split("/"):
        return fail(f"path takes a name inside the payload, not {name!r}")
    for base in (PAYLOAD, os.path.join(PAYLOAD, "docs")):
        p = os.path.join(base, name)
        if os.path.exists(p):
            print(p)
            return 0
    return fail(f"no {name} in {PAYLOAD} or its docs/")


def w_rule(args: list[str]) -> int:
    script = os.path.join(PAYLOAD, "scripts", "cadence_rule.py")
    if not os.path.isfile(script):
        return fail(f"this pinned tree has no {script}: `agent-cadence path cadence.md` is its rules, read whole")
    argv = [sys.executable, script, *args]
    os.execvp(argv[0], argv)
    return 2   # not reached


def w_lift(args: list[str]) -> int:
    script = os.path.join(PAYLOAD, "scripts", "lift.py")
    if not os.path.isfile(script):
        return fail(f"this pinned tree has no {script}")
    argv = [sys.executable, script, *args]
    os.execvp(argv[0], argv)
    return 2   # not reached


def w_hook(args: list[str]) -> int:
    if not args:
        return fail("hook needs a name: session-start, or a git hook's")
    name, rest = args[0], args[1:]
    if name == "session-start":
        if rest[:1] == ["--serve"]:
            # a constellation's sibling (TD-147, cadence.md §9.12): the pin is its home's, which the
            # launcher resolved by -C; the hooks judge the sibling, so they run there, and the
            # board they read is the home's (CADENCE_HOME): the checkout -C named, which the
            # launcher left as the cwd — as the line's unpinned branch names it, never the main
            # checkout the pin was read from
            if len(rest) < 2 or not os.path.isdir(rest[1]):
                print(f"agent-cadence: hook session-start --serve needs the sibling's directory, not "
                      f"{rest[1] if len(rest) > 1 else 'nothing'} — the hooks did not run", file=sys.stderr)
                return 0   # a hook fails open
            os.environ["CADENCE_HOME"] = os.getcwd()
            os.chdir(rest[1])
            rest = rest[2:]
        script = os.path.join(PAYLOAD, "scripts", "cadence_hooks.sh")
        argv = ["bash", script, "--session-start", *rest]
    else:
        script = os.path.join(PAYLOAD, "scripts", "git-hooks", name)
        argv = [script, *rest]
    if "/" in name or name.startswith(".") or not (os.path.isfile(script) and os.access(script, os.X_OK)):
        print(f"agent-cadence: no hook {name!r} in {PAYLOAD} — it did not run", file=sys.stderr)
        return 0   # a hook fails open
    os.execvp(argv[0], argv)
    return 0   # not reached


# The cache's layout is the launcher's frozen interface (launcher/agent_cadence.py): trees/<commit>,
# sources/<key>.git, and one cache-wide lock that a launcher holds while it makes a tree.
COMMIT_RE = re.compile(r"[0-9a-f]{40}")
# The pin's other two shapes, each the launcher's or the hooks' own (cadence.md §7.9; tests/test_parity.sh
# 6d holds each to its twin): a source the launcher accepts (its SOURCE_RE), and the header line the
# shims and the seeded SessionStart line grep for, which is the only pin they see
SOURCE_RE = re.compile(r"[A-Za-z][A-Za-z0-9+.-]*://\S+|[^/\s:]+:\S+|/\S*")
PIN_HEADER_RE = re.compile(r"^[^\S\n]*\[agent-cadence\][^\S\n]*(#.*)?$", re.M)   # [^\S\n]: as grep's [[:space:]] for what TOML parses


def _cache() -> str:
    base = os.environ.get("XDG_CACHE_HOME") or os.path.join(os.path.expanduser("~"), ".cache")
    return os.path.join(base, "agent-cadence")


def _nudge() -> types.ModuleType:
    """The tree's nudge_user_attention.py, whose read_registry() is the roster's one parser (cadence.md §9.4)
    and whose declares_moved() and board_exists() say whether a repo asks its person on its ledger (§3.3) and has a board."""
    scripts = os.path.join(PAYLOAD, "scripts")
    if scripts not in sys.path:
        sys.path.insert(0, scripts)
    sys.dont_write_bytecode = True   # the tree stays as clean as it was (a pin names a commit)
    import nudge_user_attention
    return nudge_user_attention


def _pinned(checkout: str) -> tuple[str | None, str | None]:
    """(the commit a checkout's docs/cadence.toml pins or None, a problem or None). A file that is
    there but cannot be read is a problem, never "no pin": gc errs toward keeping."""
    path = os.path.join(checkout, "docs", "cadence.toml")
    if not os.path.lexists(path):
        return None, None
    try:
        import tomllib
        with open(path, "rb") as f:
            table = tomllib.load(f).get("agent-cadence")
    except (OSError, ValueError, ImportError) as e:
        return None, f"{path}: {e}"
    ref = table.get("ref") if isinstance(table, dict) else None
    if table is not None and not (isinstance(ref, str) and COMMIT_RE.fullmatch(ref)):
        return None, f"{path}: [agent-cadence] ref is not a full commit ({ref!r})"
    return ref, None


def _worktrees(repo: str) -> list[str]:
    import subprocess
    p = subprocess.run(["git", "-C", repo, "worktree", "list", "--porcelain"], capture_output=True,
                       text=True, check=False, stdin=subprocess.DEVNULL)
    if p.returncode != 0:
        return [repo]
    return [ln[len("worktree "):] for ln in p.stdout.splitlines() if ln.startswith("worktree ")]


def _take_pin(checkout: str, keep: set[str], problems: list[str]) -> None:
    """Add what a checkout pins to ``keep``, or why it cannot be read to ``problems``."""
    ref, why = _pinned(checkout)
    if why:
        problems.append(why)
    elif ref:
        keep.add(ref)


def _plan(roster: list[str]) -> tuple[set[str], list[str], list[str]]:
    """(the trees to keep, the problems that make the plan unsafe, the cached tree names)."""
    keep: set[str] = set()
    problems: list[str] = []
    for repo in roster:
        if not os.path.isdir(repo):
            problems.append(f"{repo}: on the roster but not here (unmounted, moved, or a stale line)")
            continue
        for wt in _worktrees(repo):
            if os.path.isdir(wt):
                _take_pin(wt, keep, problems)
            else:
                problems.append(f"{wt}: a worktree of {repo} that is not here (`git worktree prune` if it is gone)")
    root = os.environ.get("CADENCE_REPO_ROOT", "").strip()
    if root:
        _take_pin(root, keep, problems)   # the repo it is run from, on the roster or not
    trees = os.path.join(_cache(), "trees")
    if os.path.dirname(TREE) == trees:
        keep.add(os.path.basename(TREE))   # the tree this gc runs from
    try:
        names = sorted(n for n in os.listdir(trees) if COMMIT_RE.fullmatch(n))
    except OSError:
        names = []
    return keep, problems, names


def _gc_list(roster: list[str], trees: str) -> int:
    """`gc`: what `gc --apply` would remove, and what stops it."""
    keep, problems, names = _plan(roster)
    for why in problems:
        print(f"gc: cannot read  {why}")
    drop = [n for n in names if n not in keep]
    for n in drop:
        print(f"gc: unpinned  {os.path.join(trees, n)}")
    if not drop:
        print(f"gc: nothing to remove ({len(names)} cached, {len(keep)} pinned)")
    elif problems:
        print(f"gc: {len(drop)} tree(s) nothing readable pins — --apply refuses until the above is fixed")
    else:
        print(f"gc: {len(drop)} tree(s) nothing pins — `agent-cadence gc --apply` removes them")
    return 0


def _remove_tree(path: str) -> None:
    """Remove a cached tree, which is read-only, and say whether it is gone."""
    for d, dirs, _files in os.walk(path):
        for name in [*dirs, "."]:
            q = os.path.normpath(os.path.join(d, name))
            if not os.path.islink(q):
                os.chmod(q, 0o755)
    shutil.rmtree(path, ignore_errors=True)
    print(f"gc: removed   {path}" if not os.path.exists(path) else f"gc: could not remove {path}")


def _gc_apply(roster: list[str], trees: str) -> int:
    """`gc --apply`: remove the trees nothing pins, or none where a pin could not be read."""
    import fcntl
    os.makedirs(_cache(), exist_ok=True)
    with open(os.path.join(_cache(), "lock"), "a") as lock:
        # the scan runs under the lock too: a tree a launcher makes for a new pin is either
        # whole before the scan (and the scan sees its pin) or made after the removal
        fcntl.flock(lock, fcntl.LOCK_EX)
        keep, problems, names = _plan(roster)
        if problems:
            for why in problems:
                print(f"gc: cannot read  {why}", file=sys.stderr)
            return fail("a pin could not be read — nothing removed, since that tree may be in use")
        drop = [n for n in names if n not in keep]
        if not drop:
            print(f"gc: nothing to remove ({len(names)} cached, {len(keep)} pinned)")
        for n in drop:
            _remove_tree(os.path.join(trees, n))
    return 0


def w_gc(args: list[str]) -> int:
    if args not in ([], ["--apply"]):
        return fail("gc takes only --apply")
    try:
        roster = [str(p) for p in _nudge().read_registry() or []]
    except (OSError, ValueError) as e:
        return fail(f"the roster cannot be read ({e}) — cannot tell which trees are pinned, so none is removed")
    if not roster:
        return fail("no roster, or an empty one (cadence.md §9.2) — cannot tell which trees are pinned, "
                    "so none is removed")
    trees = os.path.join(_cache(), "trees")
    return _gc_apply(roster, trees) if args else _gc_list(roster, trees)


PIN_REF_RE = re.compile(r'^(\s*ref\s*=\s*)"([0-9a-f]{40})"[ \t]*(#.*)?$')
TABLE_RE = re.compile(r"^\s*\[")


def _git(*args: str, timeout: float | None = None) -> tuple[int, str]:
    import subprocess
    env = {k: v for k, v in os.environ.items() if k not in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE")}
    env["GIT_TERMINAL_PROMPT"] = "0"
    try:
        p = subprocess.run(["git", *args], capture_output=True, text=True, check=False,
                           stdin=subprocess.DEVNULL, env=env, timeout=timeout)
    except subprocess.TimeoutExpired:
        return 1, f"no answer in {timeout}s"
    return p.returncode, (p.stdout if p.returncode == 0 else p.stderr).strip()


def _git_bytes(*args: str) -> tuple[int, bytes]:
    """(rc, stdout or stderr as bytes) — _git for a file's content, kept byte for byte."""
    import subprocess
    env = {k: v for k, v in os.environ.items() if k not in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE")}
    p = subprocess.run(["git", *args], capture_output=True, check=False, stdin=subprocess.DEVNULL, env=env)
    return p.returncode, (p.stdout if p.returncode == 0 else p.stderr)


def _source_clone(source: str) -> tuple[str | None, str | None]:
    """(the cache's bare clone of source — the launcher's layout — fetched now under the cache's
    lock and made if the cache lost it, a problem or None). Never pruned, as the launcher never
    prunes: a tree's commit stays in the clone."""
    import fcntl
    import hashlib
    bare = os.path.join(_cache(), "sources", hashlib.sha256(source.encode()).hexdigest()[:16] + ".git")
    os.makedirs(os.path.dirname(bare), exist_ok=True)
    with open(os.path.join(_cache(), "lock"), "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if not os.path.isdir(bare):
            tmp = bare + ".tmp"
            shutil.rmtree(tmp, ignore_errors=True)
            rc, err = _git("clone", "--bare", "--quiet", "--", source, tmp, timeout=300)
            if rc != 0:
                return None, f"cloning {source} failed ({err})"
            os.rename(tmp, bare)
            return bare, None
        rc, err = _git("--git-dir", bare, "fetch", "--quiet", "--", source,
                       "+refs/heads/*:refs/heads/*", "+refs/tags/*:refs/tags/*", timeout=300)
    return bare, (None if rc == 0 else f"fetching {source} failed ({err})")


def _default_branch(source: str) -> str | None:
    """The source's default branch, asked of the source now (never the cached clone's HEAD,
    which is the default as it was when the clone was made), or None."""
    rc, out = _git("ls-remote", "--symref", "--", source, "HEAD", timeout=60)
    m = re.match(r"ref: refs/heads/(\S+)\tHEAD", out) if rc == 0 else None
    return m.group(1) if m else None


def _changes(bare: str, ref: str) -> list[str]:
    """The cadence-changes.md headings at ref, in file order."""
    rc, text = _git("--git-dir", bare, "show", f"{ref}:files/docs/cadence-changes.md")
    return [ln[3:] for ln in text.splitlines() if ln.startswith("## ")] if rc == 0 else []


def _unheadered(body: bytes) -> bytes:
    """A pointer as adopt seeds it: the synced-file header gone."""
    return SYNCED_HEADER_RE.sub("\n", body.decode("utf-8", "replace"), count=1).encode("utf-8")


def _unedited_copy_of(bare: str, new: str, rel: str, have: bytes) -> str | None:
    """The commit of the new pin's history whose files/<rel> is ``have``, with or without its synced-file header."""
    _, log = _git("--git-dir", bare, "log", "--format=%H", new, "--", f"files/{rel}")
    for c in log.split():
        rc, old = _git_bytes("--git-dir", bare, "show", f"{c}:files/{rel}")
        if rc == 0 and have in (old, _unheadered(old)):
            return c
    return None


def _pointer_step(bare: str, new: str, root: str, rel: str, body: bytes) -> tuple[str, str, bytes | None, str]:
    """_pointer_plan()'s row for one pointer, whose text in the new pin is ``body``."""
    dst = os.path.join(root, rel)
    # a link (the pointer, or a directory above it) is the repo's own arrangement, and writing
    # through it could land outside the repo: never followed
    if os.path.islink(dst) or os.path.realpath(os.path.dirname(dst)) != os.path.join(os.path.realpath(root), os.path.dirname(rel)):
        return rel, "keep", None, "a symlink, or under one: not touched"
    if not os.path.lexists(dst):
        return rel, "seed", body, "missing"
    try:
        with open(dst, "rb") as f:
            have = f.read()
    except OSError as e:
        return rel, "keep", None, f"cannot be read ({e.strerror}) — not checked"
    if have == body:
        return rel, "keep", None, "already the new pin's text"
    match = _unedited_copy_of(bare, new, rel, have)
    if match:
        return rel, "refresh", body, f"an unedited copy of {match[:12]}"
    return rel, "keep", None, "edited here (no version of it matches, line endings included): left as it is"


def _pointer_plan(bare: str, new: str, root: str) -> list[tuple[str, str, bytes | None, str]] | None:
    """TD-158: what bump does to each skill pointer of the new pin — [(path, action, body, why)], action
    one of seed | refresh | keep. A pointer is SEED (the pin plan's *Decision* 5), so only one the repo
    never edited is rewritten: equal to a version of files/<path> in the new pin's history, with or
    without its synced-file header. A missing one is seeded as adopt seeds it; an edited one is kept."""
    rc, listed = _git_bytes("--git-dir", bare, "ls-tree", "-r", "-z", "--name-only", new, "--", "files/")
    if rc != 0:
        return None
    paths = sorted(f[len("files/"):] for f in listed.decode("utf-8", "surrogateescape").split("\0")
                   if f.startswith("files/") and POINTER_RE.fullmatch(f[len("files/"):]))
    plan = []
    for rel in paths:
        rc, body = _git_bytes("--git-dir", bare, "show", f"{new}:files/{rel}")
        if rc == 0:
            plan.append(_pointer_step(bare, new, root, rel, _unheadered(body)))
    return plan


def _hand_off(source: str, new: str) -> int | None:
    """TD-174: run the bump in the target's tree, so its checks and its writes are the target's. The
    launcher execs the CURRENT pin's words.py, so a change to what bump writes (TD-158's pointer refresh,
    a format migration under *Decision* 7) would otherwise reach a repo one bump late, silently. The
    target's tree is made by this tree's copy of the launcher (its cache layout is frozen) and its
    interface checked the same way. That tree is trees/<new>, so the target's own bump finds itself
    there and goes on. Returns only when there is nothing to hand off to: an exit code to stop with, or
    None to go on here (this tree is the target, or carries no launcher to make one)."""
    if os.path.basename(TREE) == new:
        return None
    here = os.path.join(TREE, "launcher")
    if not os.path.isfile(os.path.join(here, "agent_cadence.py")):
        print(f"warning: {TREE} has no launcher/agent_cadence.py to make {new[:12]}'s tree: this bump runs "
              "the old pin's code, so a change to bump itself arrives with the next one", file=sys.stderr)
        return None
    if here not in sys.path:
        sys.path.insert(0, here)
    import agent_cadence
    try:
        tree = agent_cadence.ensure_tree(source, new)
        agent_cadence.check_interface(tree)
    except (agent_cadence.Refusal, OSError) as e:
        return fail(f"cannot make {new[:12]}'s tree to run its bump ({e}) — nothing written")
    print(f"bump: running {new[:12]}'s bump, so what it checks and writes is the new pin's (TD-174)", file=sys.stderr)
    sys.stdout.flush()
    sys.stderr.flush()
    os.execve(sys.executable, [sys.executable, os.path.join(tree, "launcher", "words.py"), "bump", new], os.environ)
    return 2   # not reached


def _without_take(bare: str, old: str, new: str, root: str) -> None:
    """TD-188 step 4: on the bump that crosses it (the old pin's ``ledger_next_id.py`` has no
    ``--without-take``, so its gate still took ``Taken by``, at every pin before the step), the open PRs
    whose new entries carry no ``**Id take:**``, which the ``ledger`` row fails from this pin — listed by
    the new pin's own ``ledger_next_id.py --without-take`` (this tree, once the bump has handed off to it),
    read in the consumer. A listing that cannot be had is a warning; the bump is written already."""
    import subprocess
    rc, was = _git("--git-dir", bare, "show", f"{old}:files/scripts/ledger_next_id.py")
    script = os.path.join(TREE, "files", "scripts", "ledger_next_id.py")
    if rc != 0 or "without-take" in was:
        return
    if os.path.basename(TREE) != new or not os.path.isfile(script):
        print("warning: the open PRs were not read for a missing Id take (this bump runs the old pin's code): "
              "run `agent-cadence run ledger_next_id.py --without-take` once the bump is merged", file=sys.stderr)
        return
    head = ("open PRs whose new entries carry no **Id take:** (agent-cadence#TD-188 step 4: the `ledger` row fails them "
            "from this pin; add the line each take printed, `ledger_next_id.py --show TD-N` to recover it):")
    try:
        r = subprocess.run([sys.executable, script, "--without-take"], cwd=root, capture_output=True,
                           text=True, timeout=180, check=False, stdin=subprocess.DEVNULL)
    except (OSError, subprocess.TimeoutExpired) as e:
        print(f"warning: the open PRs were not read for a missing Id take ({e})", file=sys.stderr)
        return
    if r.returncode != 0:
        print(f"warning: the open PRs were not read for a missing Id take: {r.stderr.strip() or r.returncode}",
              file=sys.stderr)
        return
    lines = [ln for ln in r.stdout.splitlines() if ln.strip()]
    print(head if lines else head.removesuffix(":") + ": none")
    for ln in lines:
        print(f"- {ln}")
    for ln in r.stderr.splitlines():
        print(f"warning: {ln}", file=sys.stderr)


@dataclass(frozen=True)
class Pin:
    """A repo's pin as a bump found it: the file, its bytes and tables then, and what the pin names."""
    path: str
    before: bytes
    table: dict[str, object]
    own: dict[str, object]   # the [agent-cadence] table alone
    source: str
    ref: str


def _bump_pin(root: str, path: str) -> Pin:
    """The pin in ``path``, the repo's docs/cadence.toml, for a bump to move."""
    try:
        import tomllib
        with open(path, "rb") as f:
            before = f.read()
        table = tomllib.loads(before.decode("utf-8"))
    except (OSError, ValueError, ImportError) as e:
        raise Refused(f"cannot read the pin in {path}: {e}") from None
    pin = table.get("agent-cadence")
    if not root or not isinstance(pin, dict) or not COMMIT_RE.fullmatch(str(pin.get("ref"))):
        raise Refused(f"{path} has no [agent-cadence] pin to move (agent-cadence's own repo runs from its tree)")
    return Pin(path, before, table, pin, str(pin.get("source", "")).strip(), str(pin["ref"]))


def _bump_source(source: str, checked: bool) -> tuple[str, str | None]:
    """(the source's clone in the cache, its default branch or None). ``checked``: a pin is to be moved, so what the
    source cannot answer now refuses; a listing says it and goes on."""
    bare, warn = _source_clone(source)
    if bare is None:
        raise Refused(str(warn))
    if warn and checked:
        raise Refused(f"{warn} — a bump is checked against the source as it is now, so nothing is written")
    if warn:
        print(f"warning: {warn}: listing what the cache has", file=sys.stderr)
    head = _default_branch(source)
    if head is None and checked:
        raise Refused(f"cannot ask {source} for its default branch, so a bump cannot be checked against it")
    return bare, head


def _bump_list(bare: str, source: str, old: str, head: str | None) -> int:
    """`bump` with no argument: how far behind the pin is, and the newer tags."""
    if head is None:
        print(f"warning: {source} did not say its default branch: counting from the cache's", file=sys.stderr)
        head = _git("--git-dir", bare, "symbolic-ref", "--short", "HEAD")[1]
    _, tags = _git("--git-dir", bare, "tag", "--contains", old, "--sort=-creatordate")
    newer = [t for t in tags.split() if _git("--git-dir", bare, "rev-parse", f"{t}^{{commit}}")[1] != old]
    _, ahead = _git("--git-dir", bare, "rev-list", "--count", f"{old}..{head}")
    print(f"pinned at {old}; {ahead or '?'} commit(s) on {source} {head} since"
          + (f"; newer tags: {', '.join(newer)}" if newer else "; no newer tag"))
    print("move the pin with: agent-cadence bump <tag|commit>")
    return 0


def _bump_target(bare: str, source: str, old: str, head: str | None, want: str) -> str:
    """The commit ``want`` names, checked as a pin to move to; ``old`` itself where the repo is there already."""
    rc, new = _git("--git-dir", bare, "rev-parse", "--verify", "--quiet", f"{want}^{{commit}}")
    if rc != 0:
        raise Refused(f"{want!r} is not a commit or tag of {source}")
    if new == old:
        return new
    if _git("--git-dir", bare, "merge-base", "--is-ancestor", new, f"refs/heads/{head}")[0] != 0:
        raise Refused(f"{want} ({new}) is not on {source}'s default branch {head}")
    if _git("--git-dir", bare, "merge-base", "--is-ancestor", old, new)[0] != 0:
        raise Refused(f"{want} ({new}) does not descend from the pin {old}: a rollback is a bump "
                      "the person makes by hand")
    if _git("--git-dir", bare, "cat-file", "-e", f"{new}:launcher/INTERFACE")[0] != 0:
        raise Refused(f"{want} ({new}) has no launcher/INTERFACE: it cannot be run through the launcher")
    return new


def _with_ref(text: str, new: str, tag: str) -> str | None:
    """docs/cadence.toml's text with its pin's `ref` line naming ``new``, every other byte kept; None where the pin
    has no one such line."""
    lines = text.splitlines(keepends=True)
    in_pin = False
    at: list[tuple[int, re.Match[str]]] = []
    for i, ln in enumerate(lines):
        if TABLE_RE.match(ln):
            in_pin = ln.split("#", 1)[0].strip().replace(" ", "") in ("[agent-cadence]", '["agent-cadence"]')
        elif in_pin and (m := PIN_REF_RE.match(ln.rstrip("\r\n"))):
            at.append((i, m))
    if len(at) != 1:
        return None
    i, m = at[0]
    nl = lines[i][len(lines[i].rstrip("\r\n")):]
    lines[i] = f'{m.group(1)}"{new}"' + (f"   # {tag}" if tag else "") + nl
    return "".join(lines)


def _write_pointers(root: str, pointers: list[tuple[str, str, bytes | None, str]]) -> None:
    """Do _pointer_plan()'s plan, each pointer by a rename, and say each."""
    for rel, action, body, why in pointers:
        if body is not None:
            dst = os.path.join(root, rel)
            try:
                os.makedirs(os.path.dirname(dst), exist_ok=True)
                tmp = f"{dst}.bump-{os.getpid()}"
                with open(tmp, "wb") as f:
                    f.write(body)
                os.replace(tmp, dst)
            except OSError as e:
                raise Refused(f"cannot write {rel} ({e.strerror}) — the pin is not moved; run bump again once it can be") from None
        elif why.startswith("edited"):
            print(f"warning: {rel} is {why}", file=sys.stderr)
        print(f"  {action:<7} {rel} ({why})")


def _bump_body(bare: str, source: str, old: str, new: str) -> None:
    """Print how the bump's pull request opens: the compare, and the convention changes since the old pin."""
    seen = set(_changes(bare, old))
    fresh = [h for h in _changes(bare, new) if h not in seen]
    print("\n--- the bump PR's body (Decision 7): the reviewer reads the compare, not the one-line change")
    if source.startswith("https://github.com/"):
        print(f"compare: {source.removesuffix('.git')}/compare/{old}...{new}")
    else:
        print(f"compare: git log {old}..{new} in {source}")
    print("cadence-changes since the old pin:" if fresh else "cadence-changes since the old pin: none")
    for h in fresh:
        print(f"- {h}")


def _move_pin(root: str, pin: Pin, bare: str, new: str) -> None:
    """Write the new pin, checked by the caller, in the old one's place, with the skill pointers that follow it, and
    print the bump's pull request."""
    import tomllib
    path, table = pin.path, pin.table
    rc, tag = _git("--git-dir", bare, "describe", "--tags", "--exact-match", new)
    tag = tag if rc == 0 else ""
    after = _with_ref(pin.before.decode("utf-8"), new, tag)
    if after is None:
        raise Refused(f"{path}: the pin's ref is not one line `ref = \"<commit>\"` in [agent-cadence] — move it to {new} by hand")
    if tomllib.loads(after) != dict(table, **{"agent-cadence": dict(pin.own, ref=new)}):
        raise Refused(f"{path} not changed — the edit would not read as the same file with the new ref")
    pointers = _pointer_plan(bare, new, root)
    if pointers is None:
        raise Refused(f"cannot list {new}'s skill pointers in the cache's clone — nothing written")
    with open(path, "rb") as f:
        if f.read() != pin.before:
            raise Refused(f"{path} changed while the source was fetched — nothing written; run bump again")
    # the pointers first, each by a rename, and the pin last: a write that fails leaves the pin where it
    # was, so bump runs again (a pointer already written then reads as the new pin's text)
    _write_pointers(root, pointers)
    tmp = f"{path}.bump-{os.getpid()}"
    with open(tmp, "w", encoding="utf-8", newline="") as f:
        f.write(after)
    os.replace(tmp, path)
    print(f"pin: {pin.ref} -> {new}" + (f" ({tag})" if tag else "") + f" in {path}")
    _bump_body(bare, pin.source, pin.ref, new)
    _bump_lint(bare, new, table.get("lint"), root)
    _without_take(bare, pin.ref, new, root)
    if pointers:
        print("skill pointers (agent-cadence#TD-158: an unedited one follows the pin):")
        for rel, action, _, why in pointers:
            print(f"- {action} `{rel}`: {why}")


def w_bump(args: list[str]) -> int:
    if len(args) > 1 or (args and args[0].startswith("-")):
        return fail("bump takes at most one tag or commit")
    root = os.environ.get("CADENCE_REPO_ROOT", "").strip()
    path = os.path.join(root, "docs", "cadence.toml")
    if not root or not os.path.isfile(path):
        return fail(f"no docs/cadence.toml with a [agent-cadence] pin to move in {root or 'this checkout'} "
                    "(agent-cadence's own repo runs from its tree)")
    try:
        pin = _bump_pin(root, path)
        bare, head = _bump_source(pin.source, bool(args))
        if not args:
            return _bump_list(bare, pin.source, pin.ref, head)
        new = _bump_target(bare, pin.source, pin.ref, head, args[0])
        if new == pin.ref:
            print(f"already pinned at {new}")
            return 0
        handed = _hand_off(pin.source, new)
        if handed is not None:
            return handed
        _move_pin(root, pin, bare, new)
    except Refused as e:
        return fail(str(e))
    return 0


def _sh_array(name: str) -> list[str] | None:
    """The paths in sync.sh's NAME=( … ) array: one quoted path a line (tests/test_adopt.sh holds
    this reading to bash's own)."""
    with open(os.path.join(TREE, "sync.sh"), encoding="utf-8") as f:
        text = f.read()
    m = re.search(rf"^{name}=\(\n(.*?)^\)$", text, re.S | re.M)
    return re.findall(r'^\s*"([^"]+)"\s*$', m.group(1), re.M) if m else None


def _under_temp(path: str) -> bool:
    """The retired copy's under_temp(), in Python (TD-068): is path under a temp root —
    $CADENCE_TEMP_ROOTS (colon-separated), else $TMPDIR, /tmp, /var/tmp."""
    p = os.path.realpath(path)
    roots = os.environ.get("CADENCE_TEMP_ROOTS") or f"{os.environ.get('TMPDIR') or '/tmp'}:/tmp:/var/tmp"
    for t in roots.split(":"):
        t = os.path.realpath(t).rstrip("/") if t else ""
        if t and (p + "/").startswith(t + "/"):   # a root of "/" would call every path temporary
            return True
    return False


def _register(root: str) -> None:
    """Append root to the roster, adopt's last step (cadence.md §9; the retired copy's too): idempotent, under
    flock, never a temp-dir repo onto a roster outside one; a failure is a warning, never fatal. Whether root
    is there already is read_registry()'s to say, so a line its readers take for root is never doubled, and a
    path that would read back as another (a `#`, a blank at an end, a line break) is refused (TD-366). A last line
    an editor left with no newline is ended first, or root would run on from it and both be lost (TD-412)."""
    import fcntl
    nudge = _nudge()
    d, reg = str(nudge.machine_dir()), str(nudge.registry_path())
    if _under_temp(root) and not _under_temp(d):
        print(f"  WARN  {root} is in a temp dir and {reg} is not — registration skipped (a fixture on the "
              "machine roster is polled by every roster reader). Set AGENT_CADENCE_REG_DIR=$(mktemp -d) for a test run.")
        return
    if nudge.registry_entry(root) != root or root.splitlines() != [root]:
        print(f"  WARN  {reg} cannot hold {root!r} (a `#` starts a comment there, a blank at either end is dropped, and a line is one path) "
              "— registration skipped: no view across this machine will show the repo until its path changes")
        return
    try:
        os.makedirs(d, exist_ok=True)
        with open(reg, "ab+") as f:   # bytes: a text file cannot seek back from its end
            fcntl.flock(f, fcntl.LOCK_EX)
            if root in map(str, nudge.read_registry() or []):
                print(f"  reg   already in machine registry ({reg})")
                return
            if f.seek(0, os.SEEK_END):
                f.seek(-1, os.SEEK_END)
            unended = f.read(1) not in (b"", b"\n")
            f.write(("\n" * unended + root + "\n").encode("utf-8"))   # at the end, wherever the read left off
        print(f"  reg   {root} -> machine registry ({reg})")
    except (OSError, ValueError) as e:
        print(f"  WARN  could not append to {reg} ({e}) — registration skipped; re-run adopt to retry")


POINTER_RE = re.compile(r"\.(claude|agents)/skills/[^/]+/SKILL\.md")
# payload files added after the copy mode ended (2026-10-28): no repo was ever given one, so a file at
# such a path (a docs/guides/README.md is a common one) is the repo's own (TD-319)
NEVER_COPIED = ("docs/guides/", "docs/parity-pairs.md")
SYNCED_HEADER_RE = re.compile(r"\n<!-- SYNCED FILE.*?-->\n\n", re.S)


# The seed's [lint] table (TD-335), its last: the header and the lines under it, with no comment among them.
LINT_TABLE_RE = re.compile(r"^\[lint\]\n(?:[^\n]+\n?)*\Z", re.M)
LINT_FALLBACK = "bug, dead, types, complexity"   # the tiers any repo turns on (lint.py ALWAYS_ON), where it could not be measured
LINT_SET_RE = re.compile(r"files/lint/[a-z]+-(\d{4}-\d{2})\.toml")   # parity: cadence_config.py lint_generations()
ESLINT_CONFIG_RE = re.compile(r"(?:.*/)?eslint\.config\.[cm]?[jt]s")   # parity: lint.py ESLINT_CONFIGS


def _eslint_config(repo: str) -> bool:
    """Whether git tracks an ESLint config here, through which lint.py reads JavaScript and TypeScript (TD-334)."""
    rc, listed = _git("-C", repo, "ls-files", "-z")
    return rc == 0 and any(ESLINT_CONFIG_RE.fullmatch(f) for f in listed.split("\0"))


def _lint(dest: str, *args: str) -> tuple[int, str, str]:
    """(exit code, stdout, stderr) of this tree's lint.py over dest. It leaves no bytecode in the clone adopt runs from."""
    import subprocess
    try:
        p = subprocess.run([sys.executable, os.path.join(PAYLOAD, "scripts", "lint.py"), "--repo", dest, *args],
                           capture_output=True, text=True, errors="replace", check=False, timeout=900, stdin=subprocess.DEVNULL,
                           env=dict(os.environ, PYTHONDONTWRITEBYTECODE="1"))
    except (OSError, subprocess.TimeoutExpired) as e:
        return 2, "", str(e)
    return p.returncode, p.stdout, p.stderr


def _lint_measure(dest: str) -> tuple[bool, str, str, list[str]]:
    """(whether the set has code to read here, the tiers it recommends, `on` or `off` for the type checker, what the
    person is told of it), from `lint.py --measure`, which changes nothing. The type checker is not run, since it needs the repo's install. Where it cannot run there may be code, and what stopped it is told."""
    import json
    rc, out, err = _lint(dest, "--measure", "--json", "--no-checker")
    said = [ln for ln in err.splitlines() if ln.strip()]
    try:
        found = json.loads(out) if rc == 0 else None
    except ValueError:
        found, said = None, [*said, "its answer could not be read"]
    if found is None:
        return True, LINT_FALLBACK, "off", ["this repo's code could not be measured:", *(f"  {ln}" for ln in said or [f"lint.py exited {rc}"])]
    lines, code = [], _eslint_config(dest)   # its JavaScript is not measured here: that runs the config, a program of the repo's
    if code:
        lines.append("this repo has an ESLint config, through which the set reads its JavaScript and TypeScript: `agent-cadence run lint.py --measure --repo-config`, "
                     "after the install, counts what it finds there; it runs that config, so only for code you trust")
    for language, part in found["languages"].items():
        if part["measured"]:
            code = True
            lines.append(f"{language}: what the set {found['set']} finds, by tier: "
                         + ", ".join(f"{tier} {n['new'] + n['recorded']}" for tier, n in part["tiers"].items())
                         + " (`agent-cadence run lint.py --measure` lists them)")
        else:
            lines.append(f"{language}: not measured: {part['why']}")
    return code, ", ".join(found["recommend"]["tiers"]), found["recommend"]["type_checker"], [*lines, *said]


def _lint_off(seed: str, tiers: str, checker: str) -> tuple[str, str]:
    """(the seed's docs/cadence.toml with its [lint] table commented out, these tiers and this `type-checker` in it, that table live)."""
    m = LINT_TABLE_RE.search(seed)
    if m is None:
        raise ValueError("the seed's docs/cadence.toml does not end in a [lint] table")
    table = re.sub(r"(?m)^tiers = .*$", f'tiers = "{tiers}"', re.sub(r"(?m)^type-checker = .*$", f'type-checker = "{checker}"', m[0]))
    return seed[:m.start()] + "".join(f"# {ln}" for ln in table.splitlines(keepends=True)), table


def _lint_steps(own: str | None, eslint: bool) -> list[str]:
    """How a repo that does not start with the set takes it. `own`: the table to add to a docs/cadence.toml that is the repo's; None where
    the seed's is there, commented out. `eslint`: the repo has an ESLint config, so the set runs the ESLint of its install."""
    first = ["uncomment the [lint] table at the end of docs/cadence.toml"] if own is None else \
        ["add this table at the end of docs/cadence.toml, which is the repo's own:", *(f"     {ln}" for ln in own.splitlines())]
    if eslint:
        last = ["  3. run the repo's install, which brings its ESLint, then agent-cadence run lint.py --baseline, and commit it with a `Lint-change: <why>` trailer;",
                "     where `type-checker` is on, install basedpyright in the repo's environment first, and run it there",
                "  4. put the package's install and then `agent-cadence run lint.py &&` first in `precheck`, and run both by hand before"]
    else:
        last = ["  3. agent-cadence run lint.py --baseline, and commit it with a `Lint-change: <why>` trailer; where `type-checker` is on,",
                "     install basedpyright in the repo's environment first, and run it there, after the repo's install",
                "  4. put `agent-cadence run lint.py &&` first in `precheck`, after the install where `type-checker` is on, and run agent-cadence run lint.py by hand before"]
    return ["To take the set, in a pull request of its own (nothing makes a repo take it, cadence.md §4.12.13):",
            f"  1. {first[0]}", *first[1:],
            "  2. do what the lines above ask of the repo's ruff config, if they ask anything",
            *last,
            "     the pull request opens: its precheck is still the default branch's, which does not run it yet"]


def _bump_lint(bare: str, new: str, lint: object, root: str) -> None:
    """TD-335: name the new pin's newest lint set to a repo that takes an older one, or has no [lint]. No repo is made
    to take one, and a repo that says `none` has decided."""
    rc, listed = _git("--git-dir", bare, "ls-tree", "--name-only", new, "files/lint/")
    if rc != 0:
        print(f"warning: the new pin's lint sets could not be listed: {listed}", file=sys.stderr)
        return
    sets = sorted({m[1] for ln in listed.splitlines() if (m := LINT_SET_RE.fullmatch(ln))})
    has = lint.get("set") if isinstance(lint, dict) else None
    if not sets or has == "none" or (lint is not None and (not isinstance(has, str) or has >= sets[-1])):
        return
    print(f"lint: this pin holds the lint set {sets[-1]}, and this repo "
          + (f"takes {has}" if has else "has no [lint] in docs/cadence.toml")
          + f". `agent-cadence run lint.py --measure --set {sets[-1]}` counts what it would find and changes nothing; "
          "taking it is a pull request of its own (cadence.md §4.12.13)")
    javascript = {ln for ln in listed.splitlines() if ln.startswith("files/lint/javascript-")}
    if has and f"files/lint/javascript-{sets[-1]}.toml" in javascript and f"files/lint/javascript-{has}.toml" not in javascript and _eslint_config(root):
        print(f"lint: the set {sets[-1]} also reads JavaScript and TypeScript, through this repo's own ESLint: first put the package's install into "
              "`precheck`, ahead of lint.py, in a pull request of its own that merges before the one that takes the set")


def _sha256(path: str) -> str:
    import hashlib
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


def _retire(dest: str, lock_path: str) -> list[str]:
    """Remove each synced copy the lock lists that still matches its recorded hash — sync.sh's RETIRED
    rule (TD-057) — keep an edited one with a warning, then the lock; prune the directories left empty."""
    kept, unread = [], 0
    with open(lock_path, encoding="utf-8") as f:
        for line in f:
            m = re.fullmatch(r"file: (.+?) ([0-9a-f]{64})(?: (?:755|644))?", line.rstrip("\n"))  # as --verify parses it
            if not m:
                unread += line.startswith("file:")
                continue
            rel, sha = m.groups()
            path = os.path.join(dest, rel)
            # the lock is committed, so untrusted: a path that leaves the checkout — absolute, a `..`,
            # or through a symlinked directory — is never touched
            parent = os.path.realpath(os.path.dirname(path))
            if os.path.isabs(rel) or ".." in rel.split("/") or not (parent == dest or parent.startswith(dest + os.sep)):
                print(f"  WARN  {rel}: the lock names a path outside the checkout — left alone")
                continue
            if not os.path.lexists(path):
                continue
            if os.path.islink(path) or not os.path.isfile(path):
                print(f"  WARN  {rel}: not a plain file (a symlink?) — left alone; remove it by hand")
                continue
            if _sha256(path) != sha:
                kept.append(rel)
                header = " (its SYNCED FILE header is stale now: nothing overwrites it)" if POINTER_RE.fullmatch(rel) else ""
                print(f"  WARN  {rel}: edited since it was synced — kept{header}; port what it changed and delete it by hand")
                continue
            os.remove(path)
            print(f"  gone  {rel}")
            d = os.path.dirname(path)
            while d != dest and d.startswith(dest + os.sep) and os.path.isdir(d) and not os.listdir(d):
                os.rmdir(d)
                d = os.path.dirname(d)
    if unread:
        print(f"  WARN  {unread} lock line(s) carry no sha256 (a lock older than the hashes): their copies were "
              "left alone — compare each with the pinned payload and delete it by hand")
    os.remove(lock_path)
    print("  gone  docs/cadence-sync.lock")
    return kept


COMMAND_RE = re.compile(r'("command"\s*:\s*)("(?:[^"\\]|\\.)*")')


def _seed_session_line(ref: str) -> tuple[str, str] | None:
    """The seed's SessionStart command at ``ref`` and its JSON literal as the seed's file writes it; None where it has none."""
    import json
    rc, raw = _git_bytes("-C", TREE, "show", f"{ref}:files/.claude/settings.json")
    try:
        text = raw.decode("utf-8") if rc == 0 else ""
        commands = [h.get("command", "") for e in json.loads(text)["hooks"]["SessionStart"] for h in e.get("hooks", [])]
    except (ValueError, KeyError, TypeError, AttributeError):
        return None
    command = next((c for c in commands if "cadence_hooks.sh" in c), None)
    literal = next((m.group(2) for m in COMMAND_RE.finditer(text) if json.loads(m.group(2)) == command), None)
    return None if command is None or literal is None else (command, literal)


def _link_names_hooks(path: str) -> bool:
    """Whether a settings file adopt never rewrites names cadence_hooks.sh, or cannot be read to tell."""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return "cadence_hooks.sh" in f.read()
    except OSError:
        return True   # unreadable: say so rather than pass it


def _stale_commands(text: str, seed_cmd: str) -> set[str]:
    """The SessionStart commands of a settings file that run cadence_hooks.sh by another line than the seed's."""
    import json
    old = json.loads(text)
    entries = old["hooks"]["SessionStart"] if isinstance(old, dict) and isinstance(old.get("hooks"), dict) \
        and "SessionStart" in old["hooks"] else []
    return {h["command"] for e in entries for h in e.get("hooks", [])
            if isinstance(h.get("command"), str) and "cadence_hooks.sh" in h["command"] and h["command"] != seed_cmd}


def _with_seed_line(text: str, stale: set[str], seed_cmd: str, literal: str) -> tuple[str, int] | None:
    """(the settings with each stale command made the seed's, how many), or None where that would not read back as only
    that change."""
    import json
    want = json.loads(text)
    for e in want["hooks"]["SessionStart"]:
        for h in e.get("hooks", []):
            if h.get("command") in stale:
                h["command"] = seed_cmd
    n = [0]

    def swap(m: re.Match[str]) -> str:
        if json.loads(m.group(2)) in stale:
            n[0] += 1
            return m.group(1) + literal
        return m.group(0)
    after = COMMAND_RE.sub(swap, text)
    try:
        return (after, n[0]) if json.loads(after) == want else None
    except ValueError:
        return None


def _session_line(dest: str, ref: str) -> tuple[str, str]:
    """TD-149: the migration's SessionStart line. A synced repo's `.claude/settings.json` (a SEED, so
    kept) may still run `scripts/cadence_hooks.sh` by an older line, which finds nothing once the copy
    is retired and, by design, says nothing. Each SessionStart command that runs it and is not the
    seed's line becomes the seed's line, as the seed's file writes it — a text edit that keeps every
    other byte, read back as exactly the old settings with those commands changed, or the file is left
    for a person. Returns the seed's literal (the scan below ignores it) and what was done, a line to
    print or ""."""
    seed = _seed_session_line(ref)
    if seed is None:
        return "", f"  WARN  files/.claude/settings.json at {ref} has no SessionStart line to copy (TD-149)"
    seed_cmd, literal = seed
    path = os.path.join(dest, ".claude", "settings.json")
    by_hand = ("  WARN  .claude/settings.json: {why} — replace each SessionStart command that runs "
               "scripts/cadence_hooks.sh with the seed's line (files/.claude/settings.json) by hand, or no "
               "cadence hook runs at session start (TD-149)")
    if not os.path.lexists(path):
        return literal, ""
    if os.path.islink(path) or not os.path.isfile(path):   # a dotfiles symlink is the person's, never rewritten
        return literal, by_hand.format(why="it is a symlink, never rewritten") if _link_names_hooks(path) else ""
    try:
        with open(path, encoding="utf-8", newline="") as f:
            text = f.read()
        stale = _stale_commands(text, seed_cmd)
    except (OSError, ValueError, TypeError, AttributeError, KeyError) as e:
        return literal, by_hand.format(why=f"cannot read it ({type(e).__name__}: {e})")
    if not stale:
        return literal, ""
    done = _with_seed_line(text, stale, seed_cmd, literal)
    if done is None:
        return literal, by_hand.format(why="the line would not read back as only that change")
    after, n = done
    tmp = f"{path}.pin-{os.getpid()}"
    with open(tmp, "w", encoding="utf-8", newline="") as f:
        f.write(after)
    shutil.copymode(path, tmp)
    os.replace(tmp, path)
    return literal, (f"  replaced .claude/settings.json: {n} SessionStart command(s) that ran "
                     "scripts/cadence_hooks.sh, now the seed's line (it runs the pin; TD-149)")


SIBLING_CALL_RE = re.compile(rb"\.\./(?:[^/\s\"'`]+/)?scripts/")   # ../scripts/, ../<home>/scripts/


def _gitignore(dest: str) -> None:
    """TD-168, the retired copy's step 3 (tests/fixtures/legacy_sync.sh): the lines a new repo's own .gitignore
    needs — the literal line, not the effective ignore status, since a machine's global gitignore does not
    protect a collaborator's clone. `.claude/worktrees/` sits inside the checkout, so without it every worktree
    is untracked noise a stray `git add -A` reaches into; `*.code-workspace` is generated per topic (§1); a
    `worktree-root` other than the default is ignored too, and `.claude/worktrees/` stays, for `claude
    --worktree`. Appends what is missing, after a final newline the file lacked; never through a symlink."""
    import subprocess
    lines = ["docs/session_index.md", ".claude/settings.local.json", ".claude/worktrees/", "*.code-workspace"]
    p = subprocess.run([sys.executable, os.path.join(PAYLOAD, "scripts", "cadence_config.py"), "get", "worktree-root",
                        "--repo", dest], capture_output=True, text=True, check=False, stdin=subprocess.DEVNULL)
    root = p.stdout.strip() if p.returncode == 0 else ""
    if root and root != ".claude/worktrees":
        lines.append(root.rstrip("/") + "/")
    path = os.path.join(dest, ".gitignore")
    if os.path.islink(path):
        print("  WARN  .gitignore is a symlink — not written through: add by hand " + ", ".join(lines))
        return
    try:
        try:
            with open(path, "rb") as f:
                have = f.read()
        except FileNotFoundError:
            have = b""
        present = set(have.decode("utf-8", "surrogateescape").splitlines())
        add = [ign for ign in lines if ign not in present]
        if add:
            with open(path, "ab") as f:
                f.write((b"\n" if have and not have.endswith(b"\n") else b"") + "".join(i + "\n" for i in add).encode())
    except OSError as e:   # a directory, no permission: said, and adopt goes on to the shims and the roster
        print(f"  WARN  .gitignore not written ({e.strerror or e}): add by hand " + ", ".join(lines))
        return
    for ign in lines:
        if ign in present:
            print(f"  conf  {ign} already in .gitignore")
    if add:
        for ign in add:
            print(f"  conf  {ign} added to .gitignore")


def _memory_dir(root: str) -> None:
    """TD-168, the retired copy's step 2 (tests/fixtures/legacy_sync.sh): the clone root's absolute
    docs/claude-memory, merged into its machine-local .claude/settings.local.json as autoMemoryDirectory
    (§7.2; a worktree gets its own from hydrate_worktree.sh). A value already there, a file that does not
    parse or is not an object, and a symlink are each said and left untouched; the write is one rename."""
    import json
    path = os.path.join(root, ".claude", "settings.local.json")
    memdir = os.path.join(root, "docs", "claude-memory")
    if os.path.islink(path):
        print(f"  WARN  {path} is a symlink — left untouched (a rewrite would replace the link with a plain file); "
              f"set autoMemoryDirectory to {memdir} at its real target")
        return
    data = {}
    if os.path.lexists(path):
        try:
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
            if not isinstance(data, dict):
                raise ValueError("top level is not an object")
        except (ValueError, OSError, RecursionError) as e:
            print(f"  WARN  {path} exists but could not be parsed ({e}) — left untouched; set autoMemoryDirectory "
                  f"to {memdir} by hand")
            return
    cur = data.get("autoMemoryDirectory")
    if cur == memdir:
        print("  conf  autoMemoryDirectory already set (settings.local.json)")
    elif "autoMemoryDirectory" not in data:
        data["autoMemoryDirectory"] = memdir
        tmp = f"{path}.adopt-{os.getpid()}"
        try:
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(tmp, "w", encoding="utf-8") as f:
                json.dump(data, f, indent=2)
                f.write("\n")
            os.replace(tmp, path)
        except OSError as e:
            if os.path.lexists(tmp):
                os.unlink(tmp)   # a part-written copy (a full disk) is no file to leave untracked
            print(f"  WARN  {path} not written ({e.strerror or e}): set autoMemoryDirectory to {memdir} by hand")
            return
        print(f"  conf  autoMemoryDirectory = {memdir} (settings.local.json)")
    else:
        print(f"  WARN  autoMemoryDirectory is {json.dumps(cur)} (expected {memdir}) — left alone")


UNREADABLE = (OSError, ValueError, AttributeError, TypeError, RecursionError)   # a settings file; deep nesting: RecursionError


def _session_commands(raw: bytes) -> list[str]:
    """The SessionStart commands of a settings file's bytes; one of UNREADABLE where it is not settings JSON."""
    import json
    return [str(h.get("command", "")) for g in json.loads(raw).get("hooks", {}).get("SessionStart", [])
            for h in g.get("hooks", [])]


def _session_warning(path: str, rel: str, seed: bytes, migrate: bool) -> str | None:
    """What is wrong with the cadence line of the repo's own Claude Code settings, held to the seed's."""
    want = next((c for c in _session_commands(seed) if "cadence_hooks.sh" in c), None)
    try:
        with open(path, "rb") as f:
            cmds = _session_commands(f.read())
    except UNREADABLE:
        return f"  WARN  {rel}: not readable as settings JSON; cannot check the SessionStart hook line"
    if want is None or want in cmds:
        return None
    if not any("cadence_hooks.sh" in c or "agent-cadence hook" in c for c in cmds):
        return (f"  WARN  {rel}: SessionStart lacks the cadence line, so no cadence hook runs at "
                "session start — add the one line from files/.claude/settings.json (cadence §3)")
    if migrate:
        return None
    return (f"  WARN  {rel}: the cadence SessionStart line differs from the seed — make it "
            "byte-identical to files/.claude/settings.json's (cadence §3)")


def _gemini_warning(path: str, rel: str) -> str | None:
    """Whether the repo's own Gemini CLI settings leave AGENTS.md unread."""
    import json
    try:
        with open(path, "rb") as f:
            names = (json.loads(f.read()).get("context") or {}).get("fileName")
    except UNREADABLE:
        return f"  WARN  {rel}: not readable as settings JSON; cannot check that Gemini CLI reads AGENTS.md"
    if "AGENTS.md" in (names if isinstance(names, list) else [names]):
        return None
    return (f"  WARN  {rel}: context.fileName does not name AGENTS.md, so a Gemini CLI session gets "
            'no map and no wake-up — add "AGENTS.md" to it, as files/.gemini/settings.json does '
            "(cadence §7.6, TD-111)")


def _seed_warnings(dest: str, bodies: dict[str, bytes], skip: dict[str, str], migrate: bool) -> list[str]:
    """TD-168: the retired copy's two detectors (tests/fixtures/legacy_sync.sh, the hook-wiring and
    Gemini-map ones), for a SEED the repo already had, which adopt keeps. Warn, never rewrite, never
    raise: a file nothing can read is said, and adopt goes on. On a migration a cadence line that differs
    is `_session_line`'s, which rewrites it or says why not; a missing one is warned here either way."""
    out = []
    rel = ".claude/settings.json"
    path = os.path.join(dest, rel)
    if rel not in skip and rel in bodies and os.path.isfile(path):
        out.append(_session_warning(path, rel, bodies[rel], migrate))
    rel = ".gemini/settings.json"
    path = os.path.join(dest, rel)
    if rel not in skip and os.path.isfile(path):
        out.append(_gemini_warning(path, rel))
    return [w for w in out if w]


def _home_siblings(dest: str, root: str) -> list[str]:
    """TD-147: the siblings in a home's docs/nested-repos.txt (cadence.md §9.15) whose .claude/settings.json
    or settings.local.json calls a `scripts/` one directory up (`../scripts/`, `../<dir>/scripts/` — the
    home's, §9.12; any directory name matches, so it errs toward refusing), each as a line to print; one
    not on disk to read is named too, since nothing says it does not. Read in the checkout migrated,
    else in the main checkout, where a worktree's skipped sibling still is. [] for a repo with no list."""
    try:
        with open(os.path.join(dest, "docs", "nested-repos.txt"), encoding="utf-8") as f:
            lines = f.readlines()
    except OSError:
        return []
    out = []
    for line in lines:
        fields = line.split("#", 1)[0].split()
        if not fields:
            continue
        base = next((d for d in (dest, root) if os.path.isdir(os.path.join(d, fields[0]))), None)
        if base is None:
            out.append(f"{fields[0]} (not here to read: check its .claude/settings.json by hand)")
            continue
        for name in ("settings.json", "settings.local.json"):
            rel = os.path.join(fields[0], ".claude", name)
            if not os.path.isfile(os.path.join(base, rel)):
                continue
            try:
                with open(os.path.join(base, rel), "rb") as f:
                    body = f.read(1 << 20)
            except OSError as e:
                out.append(f"{rel} (could not be read: {e})")
                continue
            n = len(SIBLING_CALL_RE.findall(body))
            if n:
                out.append(f"{rel} ({n} call(s) into the home's scripts/)")
    return out


def _seed_people(dest: str, given: str | None, migrate: bool = False, home: str = "board") -> tuple[str | None, str | None]:
    """TD-299: (the People: value the README seeded in ``home`` carries, None) or (None, why it cannot be written).
    ``home`` is ``board``, or ``ledger`` for one seeded at `Ledgerboard: 4`, whose readers take the line there (TD-437).
    ``given`` is --person's value (one name, or several separated by `,`); without it, the repo's own
    ``git config user.name``. Each name must be in ledgerboard's person grammar, which has no spaces, so a
    configured name like `Alex Smith` is refused with the line to give instead. A migration (``sync.sh --pin``)
    takes no --person, so its refusal names the git config alone."""
    cure = "set the repo's git config user.name to one" if migrate else "give --person <name>"
    scripts = os.path.join(PAYLOAD, "scripts")
    if scripts not in sys.path:
        sys.path.insert(0, scripts)
    sys.dont_write_bytecode = True
    import ledgerboard as LB
    src = "--person"
    if given is None:
        rc, given = _git("-C", dest, "config", "user.name")
        given, src = (given.strip() if rc == 0 else ""), "git config user.name"
        if not given:
            return None, (f"the {home} it seeds names who may be asked on a People: line, and there is no person "
                          "to name: " + (cure if migrate else cure + ", or set the repo's git config user.name"))
    names = [n.strip() for n in given.split(",")]
    bad = [n for n in names if not LB.is_person(n)]
    if bad:
        return None, (f"{src} gives {', '.join(repr(n) for n in bad)}, not a name the {home}'s People: line reads "
                      f"(letters, digits, `_`, `-` and `.`, no spaces): {cure}")
    if len({n.lower() for n in names}) != len(names):
        return None, f"{src} names a person twice ({given!r})"
    return ", ".join(names), None


def _named_ledger(body: bytes, name: str, people: str) -> tuple[bytes, str | None]:
    """TD-358: (the seeded ledger README for a repo whose entries have the name ``name``, why not). It declares the format
    that has a ``Prefix:`` line, and the line is ledgerboard's own writer's, which refuses a name it does not take. At that
    format the person is asked on the ledger, so ``people`` is its ``People:`` line, under the other (TD-437)."""
    scripts = os.path.join(PAYLOAD, "scripts")
    if scripts not in sys.path:
        sys.path.insert(0, scripts)
    sys.dont_write_bytecode = True
    import ledgerboard as LB
    from ledgerboard import ledger as LBL
    text, n = re.subn(r"(?m)^Ledgerboard:[ \t]*\d+[ \t]*$", "Ledgerboard: 4", body.decode("utf-8"), count=1)
    path = f"docs/ledger/{LB.LEDGER_README}"
    if not n:
        return body, "the ledger README it seeds declares no `Ledgerboard:` version"
    try:
        plan = LBL.plan_prefix(LBL.Ledger("docs/ledger", {path: text}, True), name)
    except (LB.Refused, LBL.Unusable) as e:
        return body, f"--prefix {name}: {e}"
    named = next(t for t in plan.changes.values() if t is not None)
    text = re.sub(r"(?m)^Prefix:.*$", lambda m: f"{m.group(0)}\n\nPeople: {people}", named, count=1)
    if LB.ledger_people(text) != people.split(", "):
        return body, "the People: line would not read back from the ledger README it seeds"
    return text.encode("utf-8"), None


NO_ID_SHAPE = re.compile(r"^(?:[ \t]*[-*+][ \t]+\S|#{2,6}[ \t]+(?!Summary[ \t]*$)\S)", re.MULTILINE)  # a list line, a section
SKIP_BOARD_RE = re.compile(r"^[-*+][ \t]+(?!\[[ xX]\][ \t])(?!\(none\))", re.MULTILINE)


def _read_formats(dest: str, skip: dict[str, str]) -> tuple[list[str], dict[str, str], "Board | None"]:
    """(what declares a format the pinned readers cannot read, each ledger file's text, the board or None)."""
    import ledgerboard as LB
    from ledgerboard import board as LBB
    kept = [f for f in V1_LEDGER if os.path.lexists(os.path.join(dest, f)) and f not in skip]
    if os.path.isfile(os.path.join(dest, LEDGER_README)):   # TD-160: a v2 ledger's version line
        kept.append(LEDGER_README)
    problems, texts = [], {}
    for f in kept:
        try:
            with open(os.path.join(dest, f), encoding="utf-8", errors="replace") as fh:
                texts[f] = fh.read()
        except OSError as e:
            problems.append(f"{f}: cannot read: {e}")
            continue
        why = LB.version_problem(texts[f])
        if why:
            problems.append(f"{f}: {why}")
    board = None
    if BOARD_STUB not in skip and (os.path.lexists(os.path.join(dest, BOARD_STUB)) or os.path.isdir(os.path.join(dest, BOARD_STUB[:-3]))):
        board = LB.load_board(os.path.join(dest, BOARD_STUB), LBB.fs_ls, LBB.fs_read)   # an ls that lists subdirectories
        why = LB.version_problem(board)
        if why:
            problems.append(f"{BOARD_STUB}: {why}")
    return problems, texts, board


def _lineno(text: str, m: re.Match[str]) -> int:
    return text.count("\n", 0, m.start()) + 1


def _uncommented(text: str) -> str:
    """The text with its comments blanked and its line numbers kept."""
    import ledgerboard as LB
    return LB.COMMENT_RE.sub(lambda m: "\n" * m.group(0).count("\n"), text)


def _check_ledger(dest: str, label: str, *ledger_args: str) -> list[str]:
    """The errors `ledger.py --check` finds in a ledger of the repo, or that it did not run."""
    import json
    import subprocess
    r = subprocess.run([sys.executable, os.path.join(PAYLOAD, "scripts", "ledger.py"), "--check", "--json", *ledger_args],
                       capture_output=True, text=True, cwd=dest, check=False, stdin=subprocess.DEVNULL,
                       env=dict(os.environ, PYTHONDONTWRITEBYTECODE="1"))
    try:
        return [f"{label}: ledger.py --check: {x['text']}" for x in json.loads(r.stdout)["flags"] if x["level"] == "error"]
    except (ValueError, KeyError, TypeError):
        return [f"{label}: ledger.py --check did not run (exit {r.returncode}): {(r.stderr.strip() or r.stdout.strip())[:300]}"]


def _skipped_entries(texts: dict[str, str]) -> list[str]:
    """The headings and list items of a one-file ledger that name an entry in a shape the readers skip."""
    import entry_id as I
    own = I.bare(I.names(texts.get(V1_LEDGER[0])))   # an id in a heading or a list item the readers do not read is prose: by its name
    skip_head = re.compile(rf"^(?!## {I.ID}:)#{{1,6}}[ \t]*[*_`]*{own}", re.MULTILINE)
    skip_item = re.compile(rf"^[ \t]*[-*+][ \t]+[*_`]*{own}", re.MULTILINE)
    problems = []
    for f in V1_LEDGER:
        if f in texts:
            t = _uncommented(texts[f])
            for rx, what in ((skip_head, "a heading the readers skip — an entry is `## TD-NNN: title`"),
                             (skip_item, "a list item the readers skip — an entry is a `## TD-NNN: title` body")):
                problems += [f"{f}:{_lineno(t, m)}: {what}" for m in rx.finditer(t)]
    return problems


def _rows_without_body(text: str) -> list[str]:
    """The summary rows of a one-file ledger that have no entry; in one with no entry at all, each line that may be one."""
    import ledgerboard as LB
    ledger = V1_LEDGER[0]
    bodies, rows = LB.heading_nums(text), LB.rows(text)
    problems = [f"{ledger}: summary row {r['id']} has no `## {r['id']}:` body — the readers never see it"
                for r in rows if LB._num(r["id"]) not in bodies]
    if not bodies and not rows:   # no TD ids at all: entries in a shape of its own?
        t = _uncommented(text)
        problems += [f"{ledger}:{_lineno(t, m)}: a ledger with no `## TD-NNN:` entry holds this — the readers skip it"
                     for m in NO_ID_SHAPE.finditer(t)]
    return problems


def _board_problems(dest: str, form: str | None) -> list[str]:
    """What the readers skip, or break on, in the repo's board of this ``form``."""
    import ledgerboard as LB
    from ledgerboard import board as LBB
    path = os.path.join(dest, BOARD_STUB)
    if form == "file":   # a v2 board file: its lines, as the v2 reader skips them
        t = _uncommented(LBB.fs_read(path) or "")
        return [f"{BOARD_STUB}:{_lineno(t, m)}: a list line the readers skip — an item is `- [ ] …`"
                for m in SKIP_BOARD_RE.finditer(t)]
    if form == "dir":   # a v3 board: its directory, every rule (a README list is prose)
        return [f"{os.path.relpath(p, dest) if os.path.isabs(p) else BOARD_STUB[:-3] + '/' + p}: {msg}"
                for p, msg in LB.board_dir_problems(path, LBB.fs_ls, LBB.fs_read)]
    return []


def _format_problems(dest: str, adopt: bool, skip: dict[str, str]) -> list[str]:
    """TD-133, as the retired copy's first sync did (TD-168): what in the repo's own ledger and board the
    pinned readers cannot read — [problem], empty when nothing. Any one declaring a newer major of the
    formats (`Ledgerboard: N`); for a NEW repo (``adopt``) also a ledger failing `ledger.py --check`, a v1
    or v2 one, and anything the readers would skip — an entry that is not a `## TD-NNN:` body, a summary
    row with no body, a board line that is not a `- [ ]` item. Converting a foreign ledger or board is the
    person's, so adopt refuses on any, before it writes. ``skip``: the repo's skip-seed opt-outs.
    The board is read whole through ledgerboard's ``load_board()`` (v3.0, TD-263), never as text: its version
    by ``version_problem(board)``; a v2 board file's lines by the SKIP_BOARD_RE scan, a v3 board directory by
    ``board_dir_problems()``."""
    scripts = os.path.join(PAYLOAD, "scripts")
    if scripts not in sys.path:
        sys.path.insert(0, scripts)
    sys.dont_write_bytecode = True   # the clone adopt runs from stays as clean as it was (a pin names a commit)
    problems, texts, board = _read_formats(dest, skip)
    if not adopt or problems:
        return problems
    ledger, archive = V1_LEDGER
    problems += _skipped_entries(texts)
    if ledger in texts:
        problems += _rows_without_body(texts[ledger])
        problems += _check_ledger(dest, ledger, "--ledger", os.path.join(dest, ledger), "--archive", os.path.join(dest, archive))
    # the readers take any docs/ledger/ directory as the ledger (ledger_at()), README or not, and
    # before a v1 file beside it — so the directory is checked whenever there is one
    v2 = os.path.dirname(LEDGER_README)   # ledger.py --check reads the directory
    if os.path.isdir(os.path.join(dest, v2)):
        problems += _check_ledger(dest, f"{v2}/", "--ledger", os.path.join(dest, v2))
    return problems + (_board_problems(dest, board.form) if board is not None else [])


@dataclass(frozen=True)
class Adopt:
    """What `adopt` was asked: the migration or a new repo, the names given, and the checkout named."""
    migrate: bool
    moved: bool   # --siblings-moved
    person: str | None   # TD-299: the People: line's, given; else the repo's git config user.name
    prefix: str | None   # TD-358: the name a new ledger's entries have
    checkout: str

    @property
    def word(self) -> str:
        return "sync.sh --pin" if self.migrate else "adopt"


def _adopt_args(args: list[str]) -> Adopt:
    migrate = args[:1] == ["--migrate"]
    if migrate:
        args = args[1:]
    moved = migrate and "--siblings-moved" in args
    if moved:
        args = [a for a in args if a != "--siblings-moved"]
    person, prefix, rest = None, None, []
    it = iter(args)
    for a in it:
        if a == "--person" or a.startswith("--person="):
            person = a.split("=", 1)[1] if "=" in a else next(it, "")
            if not person.strip():
                raise Refused("--person takes a name: agent-cadence -C <clone> adopt --person <name> <repo>")
        elif a == "--prefix" or a.startswith("--prefix="):
            prefix = a.split("=", 1)[1] if "=" in a else next(it, "")
            if not prefix.strip():
                raise Refused("--prefix takes the name of the repo's entries: agent-cadence -C <clone> adopt --prefix SL <repo>")
        else:
            rest.append(a)
    if len(rest) != 1 or rest[0].startswith("-"):
        raise Refused("adopt takes the repo to adopt: agent-cadence -C <an agent-cadence clone> adopt [--person <name>] [--prefix <name>] <repo>")
    return Adopt(migrate, moved, person, prefix, rest[0])


@dataclass(frozen=True)
class PinSource:
    """What a new pin names: origin's URL, this clone's HEAD, and the tag HEAD is exactly at or ""."""
    url: str
    ref: str
    tag: str


def _adopt_source(word: str) -> PinSource:
    """The source: this tree, as a clean checkout whose HEAD is on origin's default branch — never a
    commit that exists only here (a pin the source cannot serve resolves nowhere else)."""
    rc, top = _git("-C", TREE, "rev-parse", "--show-toplevel")
    if rc != 0 or os.path.realpath(top) != os.path.realpath(TREE):
        raise Refused(f"{word} runs from an agent-cadence clone, and {TREE} is not one (a cached tree has no "
                      "origin to pin): agent-cadence -C <an agent-cadence clone> adopt <repo>")
    rc, dirty = _git("-C", TREE, "status", "--porcelain", "--untracked-files=no")
    if rc != 0 or dirty:
        raise Refused(f"{TREE} has uncommitted changes: a pin names a commit, so {word} from a clean checkout")
    _, ref = _git("-C", TREE, "rev-parse", "HEAD")
    rc, source = _git("-C", TREE, "remote", "get-url", "origin")
    if rc != 0 or not source:
        raise Refused(f"{TREE} has no origin remote to pin as the source")
    if not SOURCE_RE.fullmatch(source):
        raise Refused(f"origin {source!r} is not a git URL or an absolute path, so a pin could not name it")
    # user:secret@ under any scheme, and any userinfo at all over http(s) — a bare token@ is a credential
    # there, where ssh://git@ is not
    if re.match(r"[A-Za-z][A-Za-z0-9+.-]*://[^/]*:[^/]*@", source) or re.match(r"(?i)https?://[^/]*@", source):
        raise Refused("origin's URL carries a credential (user:secret@ or token@): a pin is committed, so set origin "
                      "to a URL without one first")
    rc, head = _git("-C", TREE, "symbolic-ref", "-q", "refs/remotes/origin/HEAD")
    if rc != 0 or not head:
        raise Refused(f"{TREE} does not know origin's default branch: run `git -C {TREE} remote set-head origin -a`")
    if _git("-C", TREE, "merge-base", "--is-ancestor", ref, head)[0] != 0:
        raise Refused(f"HEAD {ref} is not on origin's default branch ({head.rsplit('/', 1)[-1]}, as last fetched): "
                      "push and merge it, or check out a commit it has — a pin names a commit the source serves")
    rc, tag = _git("-C", TREE, "describe", "--tags", "--exact-match", ref)
    return PinSource(source, ref, tag if rc == 0 else "")


def _adopt_target(a: Adopt) -> tuple[str, str]:
    """(the target's main checkout, the checkout to write): adopt writes a new repo's main checkout, where the hooks
    read the pin (*Decision* 4); the migration writes the checkout it is given — a worktree on a branch, for the PR —
    as the retired copy did."""
    rc, common = _git("-C", a.checkout, "rev-parse", "--path-format=absolute", "--git-common-dir")
    if rc != 0:
        raise Refused(f"{a.checkout} is not a git checkout")
    if os.path.basename(common) != ".git":
        raise Refused(f"{common} is not a checkout's .git directory (a bare repo, a submodule or a "
                      "separate git dir): nothing to adopt into")
    root = os.path.realpath(os.path.dirname(common))
    dest = root
    if a.migrate:
        dest = os.path.realpath(_git("-C", a.checkout, "rev-parse", "--show-toplevel")[1])
    if root == os.path.realpath(TREE) or os.path.isfile(os.path.join(root, "launcher", "words.py")):
        raise Refused(f"{root} is an agent-cadence clone: agent-cadence's own repo has no pin and runs from its tree")
    return root, dest


def _check_migration(root: str, dest: str, lock: str, moved: bool) -> None:
    """Refuse a migration of a repo that is not synced, not clean, or a home whose siblings still run its scripts/."""
    if not os.path.isfile(lock):
        raise Refused(f"{dest} has no docs/cadence-sync.lock: it is not a synced repo — adopt a new repo "
                      "with `agent-cadence -C <clone> adopt <repo>`")
    rc, dirty = _git("-C", dest, "status", "--porcelain", "--untracked-files=no")
    if rc != 0 or dirty:
        raise Refused(f"{dest} has uncommitted changes: the migration is one reviewable change, so start it "
                      f"from a clean checkout (a run that stopped part-way is undone by `git -C {dest} checkout -- .`)")
    # TD-147: a constellation's home — its siblings' SessionStart hooks run the home's scripts/,
    # which this run removes; they move first, in their own PRs (cadence.md §9.12)
    callers = _home_siblings(dest, root)
    if callers and not moved:
        raise Refused(f"{dest} is a constellation's home (docs/nested-repos.txt), and its siblings run its "
                      "scripts/, which the migration removes:\n"
                      + "".join(f"    {c}\n" for c in callers)
                      + "  move each sibling's SessionStart off the home's scripts/ first, in that sibling's own PR "
                      "(cadence.md §9.12.2), then rerun with --siblings-moved — nothing changed")
    for c in callers:
        print(f"  WARN  {c} — --siblings-moved given: that sibling's session start breaks until its PR lands")


def _own_settings(toml_path: str, word: str) -> tuple[bytes, bool, bool]:
    """(the repo's own docs/cadence.toml or b"", whether it has a pin, whether it has a [lint] table)."""
    if not os.path.lexists(toml_path):
        return b"", False, False
    try:
        import tomllib
        with open(toml_path, "rb") as f:
            raw = f.read()
        settings = tomllib.loads(raw.decode("utf-8"))
    except (OSError, ValueError) as e:
        raise Refused(f"cannot read {toml_path}: {e} — fix it, then {word}") from None
    pinned = "agent-cadence" in settings
    # a pin the shims and the SessionStart line cannot see (they grep for this header) would
    # leave every hook running a copy this repo does not have
    if pinned and not PIN_HEADER_RE.search(raw.decode("utf-8")):
        raise Refused(f"{toml_path} pins agent-cadence in another TOML form (a dotted key, an inline table, "
                      f"[ agent-cadence ]): write it under a header exactly `[agent-cadence]`, which the hooks "
                      f"detect, then {word}")
    return raw, pinned, "lint" in settings


def _check_new(root: str, sync_files: list[str], pointers: list[str], pinned: bool) -> None:
    """Refuse to adopt as new a repo that still carries synced copies."""
    carried = [f for f in [*sync_files, "docs/cadence-sync.lock"]
               if f not in pointers and not f.startswith(NEVER_COPIED) and os.path.lexists(os.path.join(root, f))]
    if carried and pinned and "docs/cadence-sync.lock" not in carried:
        # a migrated repo whose edited copies were kept for a person to port: not a synced repo
        print(f"  WARN  {len(carried)} synced path(s) still here ({', '.join(carried[:3])}) — edited copies "
              "kept by the migration: port each and delete it")
    elif carried:
        raise Refused(f"{root} carries synced copies ({', '.join(carried[:3])}{', …' if len(carried) > 3 else ''}): "
                      "moving a synced repo to a pin is the migration, `sync.sh --pin <repo>` — adopt is "
                      "for a new repo")


def _opt_outs(dest: str, toml_path: str, seed_files: list[str]) -> tuple[dict[str, str], list[str]]:
    """The repo's opt-outs (TD-072, TD-096), read by the tree's own helper: ({seed it skips: why}, the git hooks it skips)."""
    import subprocess
    p = subprocess.run([sys.executable, os.path.join(PAYLOAD, "scripts", "cadence_config.py"), "opt-outs",
                        "--repo", dest], capture_output=True, text=True, check=False, stdin=subprocess.DEVNULL)
    if p.returncode != 0:
        raise Refused(f"the opt-outs in {toml_path} could not be read: {(p.stderr or p.stdout).strip()}")
    skip_seed: dict[str, str] = {}
    skip_hooks: list[str] = []
    for line in p.stdout.splitlines():
        kind, val, why, src, _ = (line.split("\x1f") + [""] * 5)[:5]
        if kind == "warn":
            print(f"  WARN  {val}")
        elif kind == "skip-seed" and val in seed_files and val != "docs/cadence.toml":
            skip_seed[val] = f"skip-seed: {why or 'no ADR named'} — {src}"
        elif kind == "skip-seed" and val in V1_LEDGER:   # TD-299: a skip of the one-file ledger seed is the ledger's
            skip_seed[val] = f"skip-seed: {why or 'no ADR named'} — {src}"   # read by _format_problems as before
            if val == V1_LEDGER[0]:   # the archive alone never stood for the ledger
                skip_seed.setdefault(LEDGER_README, f"{skip_seed[val]} ({val})")
        elif kind == "not-adopted" and val.lstrip("§") == "4":
            skip_hooks.append("pre-push")   # §4's teeth: its only opt-out
    # TD-263: the board's two seeds are one — a skip of the stub covers its README; the README alone is refused
    if BOARD_README in skip_seed and BOARD_STUB not in skip_seed:
        raise Refused(f"{toml_path}: skip-seed names {BOARD_README} alone — it is one seed with {BOARD_STUB} "
                      f"(a stub with no directory reads as an empty board): skip {BOARD_STUB}, which covers both")
    if BOARD_STUB in skip_seed and BOARD_README in seed_files:
        skip_seed[BOARD_README] = skip_seed[BOARD_STUB]
    return skip_seed, skip_hooks


def _check_own_files(a: Adopt, dest: str, skip_seed: dict[str, str]) -> None:
    """Refuse a repo whose own ledger or board the pinned readers cannot read (TD-168), or a --prefix for a ledger
    this run does not start, before anything is written."""
    problems = _format_problems(dest, not a.migrate, skip_seed)
    if problems:
        raise Refused(f"{a.word} refuses {dest}: " + ("its own ledger or board does not read as the format (ledgerboard "
                      "SPEC.md), and adopt keeps them as they are:" if not a.migrate else
                      "a ledger or board it keeps declares a format the pinned scripts cannot read:")
                      + "".join(f"\n    {p}" for p in problems)
                      + "\n  convert or fix them (the list above is where to start), then run it again — nothing was written")
    if a.prefix is None:
        return
    # TD-358: only a ledger this run starts is named here
    there = next((f for f in (os.path.dirname(LEDGER_README), *V1_LEDGER) if os.path.lexists(os.path.join(dest, f))), None)
    if there or a.migrate:
        raise Refused(f"{a.word} refuses {dest}: --prefix names the ledger adopt starts, and this repo has one ({there or 'it is synced'}): "
                      f"run `agent-cadence run ledger.py prefix {a.prefix}` there once it is adopted — nothing was written")
    if LEDGER_README in skip_seed:
        raise Refused(f"{a.word} refuses {dest}: --prefix names the ledger adopt starts, and docs/cadence.toml skips that seed "
                      f"({skip_seed[LEDGER_README]}) — nothing was written")


def _people(a: Adopt, dest: str, on_ledger: bool, seeds_board: bool) -> str | None:
    """TD-299: who the README this run seeds names on its People: line — checked before anything is written. TD-437: the
    ledger's where it is seeded at `Ledgerboard: 4` (--prefix), whatever becomes of the board, else the board's. None
    where the run seeds neither."""
    if a.prefix is not None:
        people, why = _seed_people(dest, a.person, home="ledger")
        if people is None:
            raise Refused(f"{a.word} refuses {dest}: {why} — nothing was written")
        return people
    if (not on_ledger and seeds_board
            and not os.path.lexists(os.path.join(dest, BOARD_STUB)) and not os.path.lexists(os.path.join(dest, BOARD_README))):
        people, why = _seed_people(dest, a.person, a.migrate)
        if why:
            raise Refused(f"{a.word} refuses {dest}: {why} — nothing was written")
        return people
    if a.person is not None:
        print(f"  WARN  --person {a.person} is not written: " + (
            f"this repo asks its person on its ledger, and who may be asked is the People: line of {LEDGER_README}" if on_ledger
            else "the board's README is not seeded by this run (it is the repo's)"))
    return None


def _seed_bodies(a: Adopt, dest: str, ref: str, files: list[str], people: str | None) -> dict[str, bytes]:
    """Every seed's body, read before anything is removed, so a commit missing one fails here, not
    half-way through a migration."""
    bodies = {}
    for f in files:
        rc, body = _git_bytes("-C", TREE, "show", f"{ref}:files/{f}")
        if rc != 0:
            raise Refused(f"files/{f} is not in {ref}: {body.decode(errors='replace').strip()}")
        bodies[f] = body
    if a.prefix is not None and people is not None:
        bodies[LEDGER_README], why = _named_ledger(bodies[LEDGER_README], a.prefix, people)
        if why:
            raise Refused(f"{a.word} refuses {dest}: {why} — nothing was written")
    return bodies


def _pin_texts(toml_path: str, seed: bytes, source: PinSource, word: str) -> tuple[str, str]:
    """(docs/cadence.toml as it is, or as it is seeded; the pin's block to append), the whole read back before anything
    is removed: appended as the file's last table, the header written exactly [agent-cadence] — the one form the shims
    and the SessionStart line detect."""
    import tomllib
    if os.path.lexists(toml_path):
        with open(toml_path, encoding="utf-8", newline="") as f:
            before = f.read()
    else:
        before = seed.decode("utf-8")   # seeded below, then pinned
    block = ("\n# The agent-cadence this repo runs (agent-cadence#TD-129): `source` is never moved by a bump, and `ref` is a\n"
             f"# full commit, moved by `agent-cadence bump` in a reviewed PR. Written by `{word}`.\n"
             f'[agent-cadence]\nsource = "{source.url}"\nref = "{source.ref}"' + (f"   # {source.tag}" if source.tag else "") + "\n")
    block = ("" if not before or before.endswith("\n") else "\n") + block
    try:
        readback = tomllib.loads(before + block) == dict(tomllib.loads(before), **{"agent-cadence": {"source": source.url, "ref": source.ref}})
    except ValueError:
        readback = False
    if not readback:
        raise Refused(f"{toml_path}: the pin would not read back as written (origin {source.url!r}) — nothing "
                      "changed; add it by hand")
    return before, block


def _adopt_lint(dest: str, own: bytes | None, seed: bytes) -> tuple[list[str], str | None, bool]:
    """TD-335: (what the person is told of the lint set, the docs/cadence.toml to seed with its [lint] table commented
    out, or None to leave it as it is, whether the seed's table is live). ``own``: the repo's own file, None where it has none."""
    code, tiers, checker, said = _lint_measure(dest)
    off, table = _lint_off(seed.decode("utf-8"), tiers if code else "all", checker if code else "on")
    if own is not None:
        # an earlier adopt's own table, commented out, is not to be added a second time
        return said + _lint_steps(None if re.search(rb"(?m)^# \[lint\]$", own) else table, _eslint_config(dest)), None, False
    if code:
        return said + _lint_steps(None, _eslint_config(dest)), off, False
    return [*said, "The [lint] table in docs/cadence.toml is live: this repo starts with the whole set, and no code to record.",
            "Write `precheck` there with the repo's install and then `agent-cadence run lint.py &&` first: until it is, nothing runs the set, and /cadence's ci row says so.",
            "The first Python file needs basedpyright beside ruff, and asks for one `agent-cadence run lint.py --fix-stale`, which records their versions."], None, True


def _not_seeded(dest: str, f: str, skip_seed: dict[str, str], boardless: bool, seeded: set[str]) -> str | None:
    """The line that says why a seed is not written, or None to write it."""
    dst = os.path.join(dest, f)
    if f in skip_seed:
        return f"  skip  {f} ({skip_seed[f]}; never created)"
    v1 = next((v for v in V1_LEDGER if os.path.lexists(os.path.join(dest, v))), None)
    if f == LEDGER_README and not os.path.lexists(dst) and v1:
        # TD-299: the readers take docs/ledger/ before a one-file ledger beside it, so none is seeded there
        return f"  skip  {f} (a one-file ledger is here, {v1}: kept — `ledger.py --split` converts it)"
    if boardless and f in (BOARD_STUB, BOARD_README):
        return f"  skip  {f} (this repo asks its person on its ledger and keeps no board)"
    if f == BOARD_README and BOARD_STUB not in seeded:   # TD-263: written only where the stub is
        return f"  skip  {f} (the board {BOARD_STUB} was kept, so its directory is not seeded beside it)"
    if os.path.lexists(dst):
        return f"  keep  {f} (exists — never overwritten)"
    return None


def _write_seeds(dest: str, files: list[str], bodies: dict[str, bytes], skip_seed: dict[str, str], *,
                 pointers: list[str], boardless: bool, board_people: str | None) -> None:
    """Write each seed that is missing and say what became of each: from the pinned commit, never the clone's work tree
    (an untracked or ignored file there is no part of what the repo pins)."""
    seeded: set[str] = set()
    for f in files:
        why = _not_seeded(dest, f, skip_seed, boardless, seeded)
        if why:
            print(why)
            continue
        body = bodies[f]
        if f in pointers:   # it loses its synced-file header, since in a pinned repo it is the repo's own (SEED)
            body = SYNCED_HEADER_RE.sub("\n", body.decode("utf-8"), count=1).encode("utf-8")
        elif f == BOARD_README and board_people:   # TD-299: the People: line, written, not left to the reader
            body = body.rstrip(b"\n") + f"\n\nPeople: {board_people}\n".encode()
        dst = os.path.join(dest, f)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        with open(dst, "wb") as out:
            out.write(body)
        seeded.add(f)
        print(f"  seed  {f}")


def _write_pin(toml_path: str, before: str, block: str, source: PinSource) -> None:
    """Append the pin, checked by _pin_texts(), to the file it was checked against, in one rename."""
    now = ""
    if os.path.lexists(toml_path):
        with open(toml_path, encoding="utf-8", newline="") as f:
            now = f.read()
    if now != before:
        raise Refused(f"{toml_path} changed during the run — add the pin by hand")
    tmp = f"{toml_path}.adopt-{os.getpid()}"
    with open(tmp, "w", encoding="utf-8", newline="") as f:
        f.write(before + block)
    os.replace(tmp, toml_path)
    print(f"  pin   [agent-cadence] ref = {source.ref}" + (f" ({source.tag})" if source.tag else "") + " (docs/cadence.toml)")


def _seed_lint_record(dest: str) -> None:
    """The empty lint record of a repo that starts with the set."""
    rc, out, err = _lint(dest, "--baseline")
    said = "".join(f"\n        {ln}" for ln in out.splitlines()[1:])   # the type checker's config, where it wrote one
    print(f"  seed  {LINT_RECORD} (no fault recorded){said}" if rc == 0 else
          f"  WARN  {LINT_RECORD} was not written; run `agent-cadence run lint.py --baseline`:\n{(out + err).strip()}")


def _install_shims(root: str, skip_hooks: list[str], word: str) -> None:
    """The TD-055 shims, by the tree's own installer. Pinned, each runs `agent-cadence hook`; until the
    main checkout pins (a migration's PR not yet merged) each runs the main checkout's copy, which a
    consumer keeps in scripts/git-hooks — so that is the layout the shims name, wherever this tree is."""
    import subprocess
    env = dict(os.environ, CADENCE_HOOKS_SKIP=" ".join(skip_hooks), CADENCE_HOOKS_REL="scripts/git-hooks")
    sys.stdout.flush()   # the installer writes to the same stdout: keep the lines in order
    hooks = subprocess.run(["bash", os.path.join(PAYLOAD, "scripts", "install_git_hooks.sh"), root],
                           env=env, check=False, stdin=subprocess.DEVNULL)
    if hooks.returncode != 0:
        print(f"  WARN  the git hook shims were not installed (above) — rerun {word} once that is fixed")


def _names_scripts(path: str, ignored: bytes) -> bool:
    """Whether a file calls something under scripts/, outside the bytes ``ignored`` (b"" for none)."""
    if os.path.islink(path) or not os.path.isfile(path):
        return False
    try:
        with open(path, "rb") as fh:
            head = fh.read(1 << 20)   # a large or binary file is not a script's caller
    except OSError:
        return False
    if ignored:
        head = head.replace(ignored, b"")
    # after any path segment too: `$CLAUDE_PROJECT_DIR/scripts/`, `${r:-…}/scripts/` (TD-149)
    return b"\0" not in head and re.search(rb"(?:^|[\s`'\"(=:/])scripts/", head, re.M) is not None


def _list_callers(dest: str, kept: list[str], seed_line: bytes) -> None:
    """Decision 11: list the repo's own files that name a retired path, which move in this same change, and count the
    edited copies kept."""
    rc, files = _git_bytes("-C", dest, "ls-files", "-z")
    named = []
    for f in (files.decode("utf-8", "surrogateescape").split("\0") if rc == 0 else []):
        if not f or f in kept:   # an edited synced copy: ported and deleted, never moved
            continue
        # the seed's own line in the settings runs the pin first
        if _names_scripts(os.path.join(dest, f), seed_line if f == ".claude/settings.json" else b""):
            named.append(f)
    if named:
        print(f"\n  these files name scripts/, which the pinned repo no longer has — move each to "
              f"`agent-cadence run <script>` in this change ({len(named)}):")
        for f in named[:40]:
            print(f"    {f}")
        if len(named) > 40:
            print(f"    … and {len(named) - 40} more (git -C \"{dest}\" grep -l scripts/)")
    if kept:
        print(f"\n  {len(kept)} edited copy(ies) kept (above): port each and delete it before the PR")


def _say_line_endings(dest: str) -> None:
    """TD-187 (cadence.md §7.14): text is LF. adopt converts nothing; it says what the repo does once."""
    try:
        with open(os.path.join(dest, ".gitattributes"), "rb") as fh:
            attrs = fh.read()
    except OSError:
        attrs = b""
    if not re.search(rb"^\*[ \t]+(?:\S+[ \t]+)*eol=lf\b", attrs, re.M):
        print("\n  the repo's own .gitattributes has no `* text=auto eol=lf` line: add it by hand (cadence.md §7.14)")
    rc, eol = _git_bytes("-C", dest, "ls-files", "--eol")
    crlf = sum(1 for line in eol.splitlines() if line.startswith((b"i/crlf", b"i/mixed"))) if rc == 0 else 0
    if crlf:
        print(f"\n  {crlf} file(s) are CRLF in the index: convert them once, in a PR of their own — "
              f"git -C \"{dest}\" add --renormalize . (cadence.md §7.14)")


def _register_adopted(a: Adopt, root: str, dest: str, ref: str, kept: list[str]) -> None:
    """Register the repo, the last mutating step, with the migration's own settings line before it, and say what is
    left for the change to do."""
    seed_line = ""
    if a.migrate:
        seed_line, said = _session_line(dest, ref)
        if said:
            print(said)
    _register(root)
    if a.prefix:   # the counter reads the name from origin's default branch (cadence.md §2.2)
        print("  note  merge this adoption before the first entry is filed: until its ledger is on origin's default branch, "
              "ids are still given as TD-n")
    if a.migrate:
        _list_callers(dest, kept, seed_line.encode("utf-8"))


def _adopt_report(a: Adopt, dest: str, lint_said: list[str], warns: list[str], *, line_endings: bool) -> None:
    """What the person is told once the repo is pinned, the steps that are theirs last."""
    if lint_said:
        print("\nThe recommended lint rules:\n" + "\n".join(f"  {ln}" for ln in lint_said))
    if warns:
        print("\n" + "\n".join(warns))
    if line_endings:
        _say_line_endings(dest)
    print(f"""
Next, in {dest}:
  1. git -C "{dest}" diff and git status — nothing is committed; branch, commit, PR (a migration's
     PR also carries the moves listed above)
  2. install the launcher on every machine that works this repo (once per machine):
     {INSTALL_LINE}""" + ("" if a.migrate else """
  3. the per-clone step adopt does not do (cadence.md Adoption checklist): the repo settings
     (squash-only, auto-delete heads)"""))


def _adopt(a: Adopt) -> None:
    """w_adopt()'s run: every check, then the writes, the roster line the last of them."""
    source = _adopt_source(a.word)
    sync_files, seed_files = _sh_array("SYNC_FILES"), _sh_array("SEED_FILES")
    if not sync_files or not seed_files:
        raise Refused(f"cannot read SYNC_FILES and SEED_FILES from {os.path.join(TREE, 'sync.sh')}")
    pointers = [f for f in sync_files if POINTER_RE.fullmatch(f)]
    root, dest = _adopt_target(a)
    lock = os.path.join(dest, "docs", "cadence-sync.lock")
    if a.migrate:
        _check_migration(root, dest, lock, a.moved)
    toml_path = os.path.join(dest, "docs", "cadence.toml")
    raw, pinned, has_lint = _own_settings(toml_path, a.word)
    if not a.migrate:
        _check_new(root, sync_files, pointers, pinned)
    skip_seed, skip_hooks = _opt_outs(dest, toml_path, seed_files)
    _check_own_files(a, dest, skip_seed)
    # TD-440: a ledger here at `Ledgerboard: 4` is where the person is asked and named, so a missing board is no new
    # repo's (cadence.md §3.3): none is seeded, and a README seeded into a part of one that is here has no People: line
    nudge = _nudge()
    on_ledger = nudge.declares_moved(Path(dest, os.path.dirname(LEDGER_README)))
    boardless = on_ledger and not nudge.board_exists(Path(dest, BOARD_STUB))
    people = _people(a, dest, on_ledger, BOARD_README in seed_files and BOARD_README not in skip_seed and BOARD_STUB not in skip_seed)
    print(("migrating" if a.migrate else "adopting") + f" {dest}: agent-cadence {source.url} at {source.ref}"
          + (f" ({source.tag})" if source.tag else ""))
    files = [*seed_files, *pointers]
    bodies = _seed_bodies(a, dest, source.ref, [f for f in files if f not in skip_seed], people)
    before, block = ("", "") if pinned else _pin_texts(toml_path, bodies.get("docs/cadence.toml", b""), source, a.word)
    kept = _retire(dest, lock) if a.migrate else []
    # measured once a migration's synced scripts are gone, since they are not the repo's code
    lint_said: list[str] = []
    lint_live = False
    if not has_lint:
        lint_said, off, lint_live = _adopt_lint(dest, raw if os.path.lexists(toml_path) else None, bodies["docs/cadence.toml"])
        if off is not None:   # a comment in place of a table: it reads back as the text checked above did
            before = off
            bodies["docs/cadence.toml"] = off.encode("utf-8")
    _write_seeds(dest, files, bodies, skip_seed, pointers=pointers, boardless=boardless,
                 board_people=people if a.prefix is None else None)
    if pinned:
        print(f"  keep  {toml_path}: it already has a [agent-cadence] pin — left as it is (move it with `agent-cadence bump`)")
    else:
        _write_pin(toml_path, before, block, source)
    if lint_live and not os.path.lexists(os.path.join(dest, LINT_RECORD)):
        _seed_lint_record(dest)
    if not a.migrate:
        _gitignore(dest)   # a synced repo's were written by its first sync, and its memory path too
        _memory_dir(root)
    _install_shims(root, skip_hooks, a.word)
    _register_adopted(a, root, dest, source.ref, kept)
    _adopt_report(a, dest, lint_said, _seed_warnings(dest, bodies, skip_seed, a.migrate),
                  line_endings=".gitattributes" in seed_files and ".gitattributes" not in skip_seed)


def w_adopt(args: list[str]) -> int:
    """Adopt a repo to a pin: the seeds (with the skill pointers, *Decision* 5), the pin, the hook shims
    and the roster line. A NEW repo, from `agent-cadence -C <clone> adopt <repo>`; a synced one only through
    `sync.sh --pin <repo>` (`adopt --migrate`), the migration's last sync (*Decision* 11), which first
    retires the synced copies and the lock."""
    try:
        _adopt(_adopt_args(args))
    except Refused as e:
        return fail(str(e))
    return 0


WORDS = {"words": w_words, "run": w_run, "path": w_path, "rule": w_rule, "lift": w_lift, "hook": w_hook,
         "gc": w_gc, "bump": w_bump, "adopt": w_adopt}


def main(argv: list[str]) -> int:
    if not argv or argv[0] not in WORDS:
        word = argv[0] if argv else ""
        return fail(f"unknown word {word!r} — the words: {', '.join(WORDS)}")
    return WORDS[argv[0]](argv[1:])


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
