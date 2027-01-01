#!/usr/bin/env python3
"""Which test files read this repo's own ledger or board (TD-361): the check on tests/ledger_readers.txt.

    python3 tests/trace_ledger_readers.py [-j N] [test_x.sh ...]     (default: every tests/*.sh, 8 at a time)

Runs each test under strace in a clone of this checkout's HEAD (commit first) and prints, for each one:
  reads  what it opened, listed or looked for under the clone's docs/ledger, docs/user_attention.md or
         docs/user_attention/. A test that has one belongs in the list.
  git    each git command that opened the clone's own .git and can show a file's content or name. Judge these
         by hand: a read through git's objects never opens the path.
A test with neither is not printed; one that failed is, since its trace may be cut short (a test that fails
only here may mind the slower run). Needs strace. Tooling: the suite does not run it, nor any consumer.
"""
from __future__ import annotations

import argparse
import collections
import functools
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
CALLS = "openat,getdents64,?statx,?newfstatat,?faccessat,?faccessat2,?open,?stat,?lstat,?access,?readlink,?readlinkat,execve"
LINE = re.compile(r"(\d+) +(?:<\.\.\. )?(\w+)")
TEXT = re.compile(r'"((?:[^"\\]|\\.)*)"')
AT = re.compile(r"[(](?:AT_FDCWD|\d+)<([^>]*)>")
QUIET = {"rev-parse", "symbolic-ref", "config", "merge-base", "remote", "interpret-trailers", "fetch", "rev-list", "maintenance"}


@functools.lru_cache(maxsize=None)
def real(path: str) -> str:
    return os.path.realpath(path)


def trace(test: str, clone: str, tmp: str) -> str:
    log = f"{tmp}/{test}.trace"
    r = subprocess.run(["strace", "-f", "-y", "--seccomp-bpf", "-qq", "-s", "4096", "-e", f"trace={CALLS}", "-e", "signal=none",
                        "-o", log, "bash", f"tests/{test}"], cwd=clone, env={**os.environ, "CI": "true"},
                       stdin=subprocess.DEVNULL, capture_output=True, text=True, errors="replace", check=False)
    own = re.compile(re.escape(clone) + r"/(docs/(?:ledger|user_attention(?:\.md)?)(?:/.*)?)$")
    argv: dict[str, list[str]] = {}
    reads: collections.Counter[str] = collections.Counter()
    gits: collections.Counter[str] = collections.Counter()
    with open(log, errors="replace") as fh:
        for line in fh:
            m = LINE.match(line)
            if not m:
                continue
            pid, call = m.groups()
            if call == "execve":
                if " = 0" in line[-20:]:
                    argv[pid] = TEXT.findall(line[line.find("["):line.rfind("], 0x")])
                continue
            at = AT.search(line)
            for p in (TEXT.findall(line)[:1] if call != "getdents64" else [""]):
                if not at and not p.startswith("/"):   # access() and its like: strace does not say relative to where
                    continue
                # a path is as the caller wrote it, a symlink's name maybe; -y prints the real directory
                path = real(os.path.join(at.group(1) if at else "/", p))
                if hit := own.match(path):
                    reads[re.sub(r"TD-\d+\.md|\d{4}-\d\d-\d\d-\w+\.md", "<item>.md", hit.group(1))] += 1
                args = argv.get(pid, [])
                if path.startswith(f"{clone}/.git/") and args and os.path.basename(args[0]) == "git":
                    rest = args[3:] if args[1:2] == ["-C"] else args[1:]
                    if rest and rest[0] not in QUIET:
                        gits[re.sub(r"\b[0-9a-f]{40}\b", "<sha>", re.sub(r"TD-\d+", "TD-<n>", " ".join(rest)))[:200]] = 1
    os.unlink(log)
    if not (reads or gits or r.returncode):
        return ""
    out = [test + ("" if r.returncode == 0 else f"  FAILED (exit {r.returncode}): its trace may be cut short")]
    out += [f"  reads  {p}  ({n})" for p, n in sorted(reads.items())]
    return "\n".join(out + [f"  git    {g}" for g in sorted(gits)])


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-j", type=int, default=8)
    ap.add_argument("tests", nargs="*")
    a = ap.parse_args()
    # longest file first, so that a long test is not left alone at the end
    tests = a.tests or [p.name for p in sorted(HERE.glob("*.sh"), key=lambda p: -p.stat().st_size)]
    with tempfile.TemporaryDirectory(prefix="trace-") as d:
        tmp = os.path.realpath(d)
        clone = f"{tmp}/clone"
        subprocess.run(["git", "clone", "-q", str(HERE.parent), clone], check=True)
        with ThreadPoolExecutor(a.j) as pool:
            for text in pool.map(lambda t: trace(os.path.basename(t), clone, tmp), tests):
                if text:
                    print(text, flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
