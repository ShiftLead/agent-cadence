# Sourced by tests/test_adopt_scanning.sh, tests/test_adopt_scanning_gitlab.sh (TD-372) and
# tests/test_adopt_required_precheck.sh and its _gitlab.sh (TD-427), which set ROOT and S: `gh`
# and `glab` as one stand-in on PATH that answers from a JSON state, changes it on a write, and logs every write with its
# whole body; and the helpers that set that state, run the settings script and read what it said. Offline.
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/config" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR"
unset CADENCE_FORGE GH_HOST
export ADOPT_READ_SLEEP=0 ADOPT_READ_TRIES=3
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

BIN="$TMP/bin"; mkdir -p "$BIN"; export STATE="$TMP/state.json" CALLS="$TMP/calls" WRITES="$TMP/writes"
cat > "$BIN/gh" <<'SHIM'
#!/usr/bin/env python3
import json, os, sys
a = sys.argv[1:]
me = os.path.basename(sys.argv[0])
d = json.load(open(os.environ["STATE"]))
open(os.environ["CALLS"], "a").write(f"{me} {os.environ.get('GH_HOST', '-')} {' '.join(' '.join(a).split())}\n")
def write(line):
    open(os.environ["WRITES"], "a").write(line + "\n")
def save():
    json.dump(d, open(os.environ["STATE"], "w"))
def refuse(key):
    if key in d.get("deny", {}):
        print(d["deny"][key]["out"], end=""); print(d["deny"][key]["err"], file=sys.stderr); sys.exit(1)
def fields():
    got = {}
    for f, v in zip(a, a[1:]):
        if f in ("-F", "-f"):
            k, _, x = v.partition("=")
            got[k] = json.loads(x) if f == "-F" and x in ("true", "false") else x
    return got
if a[0] != "api":
    sys.exit(64)
method = a[a.index("-X") + 1] if "-X" in a else "GET"
repo = d["repo"]
if me == "gh":
    path = next(x for x in a if x.startswith("repos/"))
    alerts = path.endswith("/vulnerability-alerts")
    if method != "GET":
        body = json.loads(sys.stdin.read()) if "--input" in a else fields()
        kind = "gate" if path.endswith("/rulesets") else "alerts" if alerts else "secrets" if "--input" in a else "merge"
        write(f"{method} {path} {json.dumps(body, sort_keys=True)}")
        refuse(kind)
        if kind in d.get("garbage", []):   # an answer that is no text: forge.py's writer dies on it
            sys.stdout.buffer.write(b"\xff\xfe"); sys.exit(0)
        if kind == "gate":
            if d.get("gate_sticks", True):
                d["rulesets"]["900"] = body
        elif kind == "alerts":
            d["alerts"] = d.get("alerts_after", 204)
        elif kind == "secrets" and "blind_after" in d:
            repo["security_and_analysis"] = None
        elif kind == "secrets":
            for k, v in body["security_and_analysis"].items():
                repo["security_and_analysis"][k] = v
        else:
            repo.update(body); repo.update(d.get("merge_after", {}))
            d.setdefault("deny", {}).update(d.get("deny_after", {}))
        save(); sys.exit(0)
    part = path.partition("?")[0].split("/", 3)[3:]   # what follows repos/<owner>/<repo>
    kind = part[0].split("/")[0] if part else "repo"
    if kind in ("branches", "rules", "rulesets"):
        refuse(kind); refuse(part[0])
        if kind == "branches":
            print(json.dumps({"name": "main", "protection": d["protection"]}))
        elif kind == "rulesets":
            print(json.dumps(d["rulesets"][part[0].split("/")[1]]))
        else:   # GitHub's own: the rules of every active ruleset on the branch, each naming its ruleset
            for i, held in d["rulesets"].items():
                for rule in held["rules"] if held["enforcement"] == "active" else []:
                    print(json.dumps({**rule, "ruleset_id": int(i)}))
        sys.exit(0)
    refuse("alerts_get" if alerts else "repo")
    if alerts:
        code = d["alerts"]
        if code == 204 and d.get("lag", 0) > 0:   # reads after the write that still show the old value
            code = 404; d["lag"] -= 1; save()
        print(f"HTTP/2.0 {code} Words\nDate: today\n")
        if code >= 400:
            print("gh: Words (HTTP %d)" % code, file=sys.stderr)
        sys.exit(code >= 400)
    if "--jq" in a:
        for k in ("allow_squash_merge", "allow_merge_commit", "allow_rebase_merge", "delete_branch_on_merge"):
            print(f"{k}={json.dumps(repo.get(k))}")
    else:
        print(json.dumps(repo))
    sys.exit(0)
path = next(x for x in a if x.startswith("projects/") or x == "graphql")
if path == "graphql":
    refuse("graphql"); print(json.dumps(d["graphql"]))
elif method == "PUT":
    kind = "security" if path.endswith("/security_settings") else "merge"
    write(f"PUT {path} {json.dumps(fields(), sort_keys=True)}")
    refuse(kind)
    (d["security"] if kind == "security" else repo).update(fields()); save()
elif path.endswith("/security_settings"):
    refuse("security_get"); print(json.dumps(d["security"]))
elif path.endswith("/ci/lint?include_jobs=true"):
    refuse("lint"); print(json.dumps(d["lint"]))
else:
    d["reads"] = d.get("reads", 0) + 1; save()
    if d["reads"] == d.get("bad_read"):   # this one read of the project fails, or answers no text
        refuse("read"); sys.stdout.buffer.write(b"\xff\xfe"); sys.exit(0)
    print(json.dumps(repo))
SHIM
chmod +x "$BIN/gh"; cp "$BIN/gh" "$BIN/glab"; export PATH="$BIN:$PATH"

# state '<python that changes d>': a fresh state, all as the cadence wants it, then changed
state() {
    : > "$CALLS"; : > "$WRITES"
    python3 - "$STATE" "$BASE" "$1" <<'PY'
import json, sys
if sys.argv[2] == "github":
    d = {"repo": {"allow_squash_merge": True, "allow_merge_commit": False, "allow_rebase_merge": False,
                  "delete_branch_on_merge": True, "visibility": "public", "default_branch": "main", "permissions": {"admin": True},
                  "security_and_analysis": {"secret_scanning": {"status": "enabled"},
                                            "secret_scanning_push_protection": {"status": "enabled"}}}, "alerts": 204,
         "protection": {"enabled": False}, "rulesets": {}}
else:
    d = {"repo": {"merge_method": "ff", "squash_option": "always", "remove_source_branch_after_merge": True,
                  "squash_commit_template": "%{title} (%{local_reference})\n\n%{all_commits}", "auto_devops_enabled": False, "automatic_rebase_enabled": True,
                  "only_allow_merge_if_pipeline_succeeds": False, "allow_merge_on_skipped_pipeline": None},
         "graphql": {"data": {"project": {"securityScanners": {"available": ["SAST", "DEPENDENCY_SCANNING"]}}}},
         "security": {"secret_push_protection_enabled": True},
         "lint": {"valid": True, "errors": [], "jobs": [{"name": "test"}, {"name": "secret_detection"}, {"name": "dependency-scanning"}]}}
repo = d["repo"]
def jobs(*names):
    d["lint"]["jobs"] = [{"name": n} for n in names]
def free():
    d["graphql"]["data"]["project"]["securityScanners"]["available"] = []
def nofile():
    d["lint"] = {"valid": False, "errors": ["Please provide content of .gitlab-ci.yml"], "warnings": [], "jobs": []}
def ruleset(i, *checks, bypass=(), enforcement="active", name="mine"):
    """One on the default branch; no checks: the rule that asks for a pull request alone."""
    rule = {"type": "required_status_checks", "parameters": {"required_status_checks": [{"context": c} for c in checks]}} if checks else {"type": "pull_request"}
    d["rulesets"][str(i)] = {"id": i, "name": name, "enforcement": enforcement, "bypass_actors": list(bypass), "rules": [rule]}
def protect(level, *checks):
    d["protection"] = {"enabled": True, "required_status_checks": {"enforcement_level": level, "contexts": list(checks), "checks": [{"context": c} for c in checks]}}
def deny(key, err, out=""):
    d.setdefault("deny", {})[key] = {"err": err, "out": out}
exec(sys.argv[3])
json.dump(d, open(sys.argv[1], "w"))
PY
}
# by name, without the required precheck's row, which a repo given by name does not get judged on
run() { out=$(bash "$S" --no-required-precheck "$@" "$SLUG" 2>&1 </dev/null); rc=$?; }
row() { grep -qE "^  $1 +$2 " <<< "$out"; }
writes() { cat "$WRITES"; }
# check NAME RC — the last run's exit code, then every test given on stdin as a command, one a line
check() {
    local name="$1" want="$2" t; [ "$rc" = "$want" ] || { bad "$name: rc=$rc, want $want: $out"; return; }
    while IFS= read -r t; do
        # joined by ; only the last would count
        if grep -qE '; (row|said|last|nowrites|!|\[|grep)( |$)' <<< "$t"; then bad "$name: join its tests with &&, not ;: $t"; return; fi
        [ -z "$t" ] || eval "$t" || { bad "$name: failed [$t]: $out / writes: $(writes)"; return; }
    done
    ok "$name"
}
said() { grep -qF -- "$1" <<< "$out"; }
nowrites() { [ ! -s "$WRITES" ]; }
last() { [ "$(tail -1 <<< "$out")" = "$1" ]; }

# what cannot be read: exit 2, and --apply writes nothing, a drifted merge setting beside it included
unreadable() {  # NAME ROW STATE [WORDS]
    export ROW="$2" WORDS="${4:-cannot verify}"
    state "$3"; run --check
    check "$BASE: $1 is unreadable, exit 2" 2 <<< 'row unreadable $ROW && said "$WORDS" && said "cannot verify" && ! said "clean"'
    run --apply --yes
    check "$BASE: …and --apply writes nothing ($1)" 2 <<< 'nowrites'
}

# a checkout of the repo, which alone the required precheck is judged in (TD-427)
G="$TMP/clone"; git init -q "$G"; mkdir -p "$G/docs"
origin() { git -C "$G" remote remove origin 2>/dev/null; git -C "$G" remote add origin "$1"; }
sets() { printf 'precheck = "make check"\n' > "$G/docs/cadence.toml"; }
here() { out=$(cd "$G" && bash "$S" "$@" 2>&1 </dev/null); rc=$?; }   # the checkout's own repo
PC=cadence/precheck
