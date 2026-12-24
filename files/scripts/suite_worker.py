#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/suite_worker.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""suite_worker: run a precheck's suite on another machine of the person's, over ssh (TD-401).

`precheck.py` takes a slot on a worker when one is free, before one of this machine's own (suite_slot.py),
and records the verdict here, so the worker needs no forge login. The workers are the person's, in this
machine's `~/.config/agent-cadence/cadence.toml` (cadence.md §9.18.6), and none is used until one is named:

    [[suite-workers]]
    host = "builder1"            # what `ssh` takes: a Host of ~/.ssh/config, or user@name; it logs in with no prompt
    dir = "suite-worker"         # a folder under the login's home there, made by hand
    repos = ["my-repo"]          # the repos, by origin's name, whose suites it has the tools for
    memory = "10G"               # the most one suite may hold; past it the suite is ended and run here instead
    cpus = 12                    # the most cores one suite may use
    slots = 1                    # suites at once there (default 1)
    needs = ["node", "pdm"]      # commands that must be on the suite's PATH there, or the worker is passed over
    name = "b1"                  # how a recorded status names it (default: it names no host)

A tool a test skips without belongs in `needs`: missing on the worker, it would make a pass there prove less.

On the worker `<dir>/home` is the suite's HOME, `<dir>/home/.local/bin` leads its PATH, `<dir>/repos/<repo>.git`
holds the commits sent to it, and `<dir>/runs/<id>/head` is one run's clean worktree, removed at its end (one a
kill left is removed by a later run once it is over a day old). It needs git, bash and systemd's user manager.
The suite runs as a user unit with the caps above and no swap, and gets none of this machine's environment.
The caps are no sandbox: the code runs as the login there. A fork's PR never goes to a worker.

A worker's verdict counts only when the run says, at its very end, how the command exited. Anything else is no
verdict: the worker cannot be reached, lacks a tool or the memory, the link drops, or the memory cap ends the
suite. precheck.py then says why and starts again on this machine. A command that failed there is a red, as here.

One machine hands the slots out: they are files `worker-<host>-<k>` beside suite_slot.py's own, held by `flock`.
A worker named by two machines' settings is counted by each alone. `CADENCE_SUITE_WORKERS=off` uses none, for one run.
Stdlib only."""
from __future__ import annotations

import base64
import fcntl
import json
import os
import re
import secrets
import shlex
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))
import cadence_config as C  # noqa: E402 a sibling, found by the line above
import suite_slot as S  # noqa: E402 a sibling, found by the line above

KEY = "suite-workers"
ENV_OFF = "CADENCE_SUITE_WORKERS"
SSH = ("ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=5", "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=4")
PROBE_S = 12.0    # the longest a look at a worker may take; the wait for a slot stands still meanwhile
SEND_S = 300.0    # the longest a push of the commit may take
STOP_S = 30.0
MARK = b"cadence-suite-worker"

PROBE = r"""
cd "$HOME/$dir" 2>/dev/null || { echo "no folder $dir there"; exit 0; }
PATH="$PWD/home/.local/bin:/usr/local/bin:/usr/bin:/bin"
for c in git systemd-run $needs; do command -v "$c" >/dev/null || { echo "it has no $c"; exit 0; }; done
systemctl --user show-environment >/dev/null 2>&1 || { echo "its user systemd does not answer"; exit 0; }
free=$(awk '/^MemAvailable:/ {print int($2 / 1024)}' /proc/meminfo)
[ "$free" -ge "$mem_mb" ] || { echo "short of memory, $free MB free of $mem_mb"; exit 0; }
mkdir -p home repos runs && { [ -d "repos/$repo.git" ] || git init -q --bare "repos/$repo.git"; } || { echo "cannot write in $dir"; exit 0; }
echo ready
"""

# Inside the unit. The mark is printed only when the command itself exited: a stop or a cap leaves none.
RUN = r"""
W="$B/runs/$id"; G="$B/repos/$repo.git"
gone() { cd "$B"; chmod -R u+rwX "$W" 2>/dev/null; rm -rf "$W"; git --git-dir="$G" worktree prune; git --git-dir="$G" update-ref -d "refs/precheck/$id"; }
trap gone EXIT; trap 'exit 143' TERM INT HUP
find "$B/runs" -mindepth 1 -maxdepth 1 -type d -mmin +1440 -exec chmod -R u+rwX {} + -exec rm -rf {} + 2>/dev/null
mkdir -p "$W/suites" && git --git-dir="$G" worktree add -q --detach "$W/head" "$sha" || exit 97
cd "$W/head" || exit 97
export CADENCE_SUITE_DIR="$W/suites"
[ -z "$pr" ] || export CADENCE_PR_HEAD="$sha" CADENCE_PRECHECK_NOTE="$W/note"
[ -z "$base" ] || export CADENCE_PR_BASE="$base"
cg="/sys/fs/cgroup$(sed -n 's/^0:://p' /proc/self/cgroup)"
killed() { awk '$1 == "oom_kill" {n = $2} END {print n + 0}' "$cg/memory.events" 2>/dev/null || echo 0; }
before=$(killed)
env -u B -u id -u repo -u sha -u pr -u base -u cmd -u nonce bash -c "$cmd" </dev/null 2>&1; rc=$?
if [ "$(killed)" != "$before" ]; then
  echo "suite worker: the memory cap ended part of the suite"; exit 98
fi
printf '\ncadence-suite-worker %s %s %s %s %s\n' "$nonce" "$rc" "$(awk '$1 == "usage_usec" {print $2}' "$cg/cpu.stat" 2>/dev/null || echo 0)" \
  "$(cat "$cg/memory.peak" 2>/dev/null || echo 0)" "$(head -c 200 "$W/note" 2>/dev/null | base64 -w0)"
"""


def _vars(**kv: object) -> str:
    return "".join(f"{k}={shlex.quote(str(v))}\n" for k, v in kv.items())


def _ssh(host: str, script: str) -> list[str]:
    """The argv that runs `script` under bash on the host, whatever the login's shell."""
    return [*SSH, host, f"bash -c {shlex.quote(script)}"]


def mem_mb(size: str) -> int:
    return int(size[:-1]) * (1024 if size[-1] == "G" else 1)


def workers(repo: str) -> list[dict]:
    """The workers this machine names for the repo; none when told so, or when the setting cannot be read (said)."""
    if os.environ.get(ENV_OFF, "").strip().lower() == "off" or not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.-]*", repo):
        return []
    try:
        v, _ = C.resolve(KEY, C.sources(None))
    except C.ConfigError as e:
        print(f"precheck: {KEY} not read ({e}) — no worker is used", file=sys.stderr, flush=True)
        return []
    return [w for w in v if repo in w["repos"]] if isinstance(v, list) else []


def probe(w: dict, repo: str) -> str | None:
    """None when the worker can take a run now, else why not."""
    script = _vars(dir=w["dir"], repo=repo, needs=" ".join(w["needs"]), mem_mb=mem_mb(w["memory"])) + PROBE
    try:
        r = subprocess.run(_ssh(w["host"], script), stdin=subprocess.DEVNULL, capture_output=True, text=True,
                           timeout=PROBE_S, check=False)
    except subprocess.TimeoutExpired:
        return f"no answer in {PROBE_S:.0f}s"
    except OSError as e:
        return f"ssh: {e.strerror or e}"
    said = (r.stdout.strip().splitlines() or [""])[-1]
    if r.returncode == 0 and said:
        return None if said == "ready" else said
    return (r.stderr.strip().splitlines() or [f"ssh exited {r.returncode}"])[-1]


class Held:
    """A held slot of a worker, with the face precheck.py uses of suite_slot.Slot. Closing its file frees it."""

    def __init__(self, fd: int, w: dict, k: int, repo: str) -> None:
        self.fd, self.w, self.repo, self.waited = fd, w, repo, 0.0
        self.n = f"{k} of worker {w['host']}"
        self.id = f"{int(time.time())}-{secrets.token_hex(4)}"
        self.unit = f"cadence-suite-{self.id}"

    def env(self) -> dict[str, str]:
        return {}

    def release(self) -> None:
        if self.fd >= 0:
            try:
                os.ftruncate(self.fd, 0)
            except OSError:
                pass
            os.close(self.fd)
            self.fd = -1

    def argv(self, root: str, sha: str, cmd: str, result: Path, bound: float, base: tuple[str, str] | None, pr: bool) -> list[str]:
        """The local process that is this run: it sends the commit, streams the output and leaves `result`."""
        job = {"w": self.w, "repo": self.repo, "id": self.id, "unit": self.unit, "root": root, "sha": sha, "cmd": cmd,
               "result": str(result), "bound": int(bound), "base": base[0] if base else "", "pr": pr}
        return [sys.executable, "-I", os.path.abspath(__file__), "_run", json.dumps(job)]

    def stop(self) -> None:
        """End the run there: killing its local process does not reach it. Quiet when it has ended already."""
        script = f"systemctl --user stop {shlex.quote(self.unit)} 2>/dev/null; true"
        try:
            r = subprocess.run(_ssh(self.w["host"], script), stdin=subprocess.DEVNULL, capture_output=True, timeout=STOP_S, check=False)
            if r.returncode == 0:
                return
        except (OSError, subprocess.TimeoutExpired):
            pass
        print(f"precheck: could not tell worker {self.w['host']} to stop {self.unit} — it ends by itself at its own time limit",
              file=sys.stderr, flush=True)


class Pool:
    """The workers one run may use. `take()` never waits: it is asked at each look of suite_slot.take()."""

    def __init__(self, repo: str) -> None:
        self.repo, self.left = repo, workers(repo)

    def __bool__(self) -> bool:
        return bool(self.left)

    def take(self, d: Path, rec: dict) -> Held | None:
        for w in list(self.left):
            held = self._lock(d, w)
            if held is None:
                continue
            try:
                why = probe(w, self.repo)
                if why is None:
                    os.ftruncate(held.fd, 0)
                    os.pwrite(held.fd, json.dumps({**rec, "since": time.time(), "unit": held.unit}).encode(), 0)
                    return held
            except BaseException:   # a stop, or a file that cannot be written: the slot is not kept
                held.release()
                raise
            held.release()
            self.left.remove(w)   # not asked again by this run
            print(f"precheck: worker {w['host']} is passed over: {why}", file=sys.stderr, flush=True)
        return None

    def _lock(self, d: Path, w: dict) -> Held | None:
        """The worker's first free slot, locked; None when all are held."""
        for k in range(w["slots"]):
            fd = -1
            try:
                fd = os.open(d / f"worker-{w['host']}-{k}", os.O_RDWR | os.O_CREAT, 0o644)
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                return Held(fd, w, k, self.repo)
            except OSError:
                if fd >= 0:
                    os.close(fd)
        return None


def read_result(path: Path) -> dict | None:
    """What a run on a worker left, or None: it gave no verdict."""
    try:
        r = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    return r if isinstance(r, dict) and isinstance(r.get("rc"), int) else None


def _send(j: dict) -> str | None:
    """Push the commit, and the base the PR is compared with, to the worker's repo; None, or why not."""
    # never this clone's pre-push hook, which guards the forge's branches
    refs = [f"{j['sha']}:refs/precheck/{j['id']}", *([f"{j['base']}:{j['base']}"] if j["base"] else [])]
    try:
        r = subprocess.run(["git", "push", "-q", "--force", "--no-verify", f"{j['w']['host']}:{j['w']['dir']}/repos/{j['repo']}.git", *refs],
                           cwd=j["root"], env={**os.environ, "GIT_SSH_COMMAND": shlex.join(SSH)}, stdin=subprocess.DEVNULL,
                           capture_output=True, text=True, timeout=SEND_S, check=False)
    except subprocess.TimeoutExpired:
        return f"the commit was not sent in {SEND_S:.0f}s"
    return None if r.returncode == 0 else (r.stderr.strip().splitlines() or ["git push failed"])[-1]


def run(j: dict) -> int:
    """One run, as precheck.py's child: stdout is the suite's output, `result` its verdict when it gave one."""
    why = _send(j)
    if why:
        print(f"suite worker: {why}", flush=True)
        return 1
    w, nonce = j["w"], secrets.token_hex(16)
    inner = _vars(id=j["id"], repo=j["repo"], sha=j["sha"], base=j["base"], pr="1" if j["pr"] else "", cmd=j["cmd"], nonce=nonce) + RUN
    props = {"MemoryMax": w["memory"], "MemorySwapMax": "0", "CPUQuota": f"{w['cpus'] * 100}%", "RuntimeMaxSec": j["bound"],
             "OOMScoreAdjust": 1000, "TimeoutStopSec": 20}
    script = _vars(dir=w["dir"]) + 'cd "$HOME/$dir" || exit 96; B=$PWD\nexec ' + " ".join(
        ["systemd-run", "--user", "--wait", "--pipe", "--quiet", "--collect", f"--unit={j['unit']}",
         *(f"--property={k}={v}" for k, v in props.items()),
         'env -i B="$B" HOME="$B/home" USER="$USER" LOGNAME="$USER" SHELL=/bin/bash LANG=C.UTF-8 TERM=dumb',
         'XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" DBUS_SESSION_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS"',
         'PATH="$B/home/.local/bin:/usr/local/bin:/usr/bin:/bin"', "bash -c", shlex.quote(inner)])
    p = subprocess.Popen(_ssh(w["host"], script), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    result = None
    for raw in iter(p.stdout.readline, b""):
        f = raw.split()
        if len(f) >= 5 and f[0] == MARK and f[1] == nonce.encode():
            result = {"rc": int(f[2]), "cpu_s": int(f[3]) / 1e6, "peak_mem": int(f[4]),
                      "note": base64.b64decode(f[5]).decode("utf-8", "replace") if len(f) > 5 else ""}
            continue
        sys.stdout.buffer.write(raw)
        sys.stdout.buffer.flush()
    p.wait()
    if result is None:
        print(f"suite worker: {w['host']} gave no verdict (ssh exited {p.returncode})", flush=True)
        return 1
    tmp = Path(j["result"] + ".tmp")
    tmp.write_text(json.dumps(result), encoding="utf-8")
    os.replace(tmp, j["result"])
    return result["rc"]


def main(argv: list[str]) -> int:
    if len(argv) == 2 and argv[0] == "_run":   # started by precheck.py, never by hand
        return run(json.loads(argv[1]))
    if argv in (["-h"], ["--help"]):
        print((__doc__ or "").strip())
        return 0
    if argv != ["status"]:
        print("usage: suite_worker.py status   (--help says more)", file=sys.stderr)
        return 2
    try:
        named, _ = C.resolve(KEY, C.sources(None))
    except C.ConfigError as e:
        print(f"suite_worker: {e}", file=sys.stderr)
        return 2
    held = {p.name: r for p in S.slot_dir().glob("worker-*") if (r := S._read(p))}
    if not isinstance(named, list) or not named:
        print(f"no {KEY} in this machine's cadence.toml")
        return 0
    bad = 0
    for w in named:
        for repo in w["repos"]:
            why = probe(w, repo)
            bad += why is not None
            print(f"{w['host']}, {repo}: {why or 'ready'} ({w['slots']} at once, {w['memory']}, {w['cpus']} cores each)")
    for name, r in sorted(held.items()):
        print(f"  {name}: {S._who(r)} (pid {r['pid']})")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
