#!/usr/bin/env bash
# The recommended lint sets, files/lint/ (TD-330; docs/plans/2026-12-17-recommended-lint-set-and-baseline.md §1, §4):
# a released generation's rules and settings never change, every code has a text that teaches, and the ruff it was
# read from still knows each code. Offline; the last part needs ruff and SKIPs loudly without it (red under CI).
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$DC" || exit 1
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

# Checks a set's table, printing one line per fault. Run on each file, and on broken copies below.
CHECK='
import datetime, hashlib, json, sys, tomllib
sys.path.insert(0, "files/scripts")
import lint
# sha256 of json.dumps(the file less its teaching keys, sort_keys=True). A released line is never edited: a rule or a
# setting that changes is a new generation, with a file and a line of its own.
RELEASED = {
    "python-2026-12.toml": "d28d9b7c3dbf6df75468f7c31eb6bd52808482a51841bd23b9c5dd64e5598679",
    "python-2027-01.toml": "9cdb210e1df4c6697abedf066f041a406c3600c0953526c8263e5b29dacbedcf",
    "javascript-2027-02.toml": "2c71d494e75c30fd7aadbcbe5899b4253b1dbb75d42f5c1e5b3349f3b2953305",
}
SAME = {"python-2027-02.toml": "python-2027-01.toml"}   # those of one key, which must lead to a released one
def bare(v):
    if isinstance(v, dict):
        return {k: bare(x) for k, x in v.items() if k not in lint.TEACHING}
    return [bare(x) for x in v] if isinstance(v, list) else v
def dated(v):
    if isinstance(v, (dict, list)):
        return any(dated(x) for x in (v.values() if isinstance(v, dict) else v))
    return isinstance(v, (datetime.date, datetime.time))
def lead(name, text):
    s = text.get("lead", "")
    if not (0 < len(s) <= 200 and s.endswith(".") and ". " not in s and "\n" not in s):
        print(f"{name}: its lead is not one sentence of at most 200 characters ending in a full stop")
    if any("\n" in text[k] for k in lint.TEACHING if k in text):
        print(f"{name}: a text runs over a line")
def language_of(name):
    return name.partition("-")[0]
def check(name, raw):
    d = tomllib.loads(raw)
    if name in SAME:
        language, _, generation = name.removesuffix(".toml").partition("-")
        if lint.cadence_config.lint_generation(generation)[language] != tomllib.load(open("files/lint/" + SAME[name], "rb")):
            print(f"{name}: it does not lead to {SAME[name]}")
        return None
    if dated(d):
        return print(f"{name}: holds a TOML date or time, which the digest cannot take")
    got = hashlib.sha256(json.dumps(bare(d), sort_keys=True).encode()).hexdigest()
    if RELEASED.get(name) != got:
        print(f"{name}: its rules or settings are not the released ones ({got})")
    for code, rule in d["rule"].items():
        if rule["tier"] not in lint.cadence_config.LINT_TIERS:
            print(f"{name}: {code} is in no tier")
        if not lint.text_for(code, d):
            print(f"{name}: {code} has no text, of its own or of its family")
    for kind in ("rule", "family"):
        for k, t in d[kind].items():
            if kind == "family" or set(t) - {"tier", "options"}:
                lead(f"{name} {k}", t)
    if language_of(name) == "javascript":
        lead(f"{name} syntax", d["syntax"])
        return None
    lead(f"{name} format", d["format"])
    checker = d["tool"].get("basedpyright")
    if checker:
        for k, t in {"": checker, **checker["text"]}.items():
            lead(f"{name} basedpyright {k}", t)
'
got() { python3 -c "$CHECK$1" 2>&1; }
out=$(got '
import os
on_disk = sorted(n for n in os.listdir("files/lint"))
if on_disk != sorted([*RELEASED, *SAME]): print(f"files/lint holds {on_disk}, the released are {sorted([*RELEASED, *SAME])}")
for n in on_disk: check(n, open("files/lint/" + n, encoding="utf-8").read())
for k, t in lint.OWN.items(): lead("lint.py " + k, t)')
[ -z "$out" ] && ok "1 each released set is as released, and every code has a text of the right shape" || bad "1 $out"

broken() { # $1 what, $2 a python edit of raw, $3 the line expected
  out=$(got "
raw = open('files/lint/python-2026-12.toml', encoding='utf-8').read(); new = $2
assert new != raw
check('python-2026-12.toml', new)")
  if [ "$3" = none ]; then [ -z "$out" ]; else grep -qF -- "$3" <<< "$out"; fi && ok "$1" || bad "$1: $out"
}
broken "2 a rule taken out is caught" "raw.replace('B002 = { tier = \"bug\" }', '')" "are not the released ones"
broken "2b a setting changed is caught" "raw.replace('max-complexity\" = 10', 'max-complexity\" = 12')" "are not the released ones"
broken "2c a teaching text may change" "raw.replace('a catch-all also hides', 'it also hides')" none
broken "2d a family with no text is caught" "raw.replace('[family.PLE]', '[left-out.PLE]')" "PLE0100 has no text"
broken "2e a lead of two sentences is caught" "raw.replace('Open a file in a \`with\`.', 'Open it. Use \`with\`.')" "SIM115: its lead is not one sentence"
broken "2f a date is caught" "raw.replace('language = ', 'released = 2026-12-23\nlanguage = ')" "holds a TOML date"

# 3. the codes design §4 asks a text of their own for
out=$(got '
d = tomllib.load(open("files/lint/python-2027-01.toml", "rb"))
own = "E731 E741 E742 E743 BLE001 S110 S112 RUF006 RUF100 PGH004 F401 F841 ERA001 C901 B007 B023 B905 ANN001 ANN002 ANN003 ANN201 ANN202 ANN204 ANN205 ANN206 " \
      "PLW1510 DTZ001 DTZ005 DTZ007 DTZ011 UP012 UP031 UP033 UP037 SIM105 SIM115"
print(*(c for c in own.split() if "lead" not in d["rule"].get(c, {})))')
[ -z "$out" ] && ok "3 each code whose cure is its own, or that a trial reported, has its own text" || bad "3 no text of its own: $out"

# 3b. the rules of 2026-12, and the type checker beside them (TD-333)
out=$(got '
old, new = (tomllib.load(open(f"files/lint/python-{g}.toml", "rb")) for g in ("2026-12", "2027-01"))
checker = new["tool"].pop("basedpyright")
same = [k for k in ("rule", "family", "setting", "format", "left-out", "tool") if old[k] != new[k]]
opens = [r for r in ("reportOptionalMemberAccess", "reportArgumentType", "reportAttributeAccessIssue", "reportReturnType") if not any(r.startswith(t) for t in checker["text"])]
print(*same, *opens)')
[ -z "$out" ] && ok "3b 2027-01 holds the rules and texts of 2026-12, and a text for each of the commonest type errors" || bad "3b $out"

# 3c. JavaScript: the rules design §2 of TD-334 names, those that take options with them written out, and texts of their own
out=$(got '
d = tomllib.load(open("files/lint/javascript-2027-02.toml", "rb")); r = d["rule"]
tiers = {t: sorted(c for c in r if r[c]["tier"] == t) for t in ("bug", "dead", "complexity", "style")}
print(len(tiers["bug"]), tiers["dead"], tiers["complexity"], tiers["style"], r["complexity"]["options"], r["eqeqeq"]["options"], len(d["typescript"]["off"]), set(d["typescript"]["off"]) <= set(r))
print(*(c for c in ("complexity", "no-undef", "no-unused-vars", "no-empty", "eqeqeq") if "lead" not in r[c]))
print(*(c for c, t in [*r.items(), *d["family"].items()] if "lead" in t and not ("-- <why>" in t["excuse-when"] and "reportUnusedDisableDirectives" in t["excuse-when"])))' | xargs)
[ "$out" = "58 [no-empty, no-unreachable, no-unused-vars] [complexity] [eqeqeq, no-var, prefer-const] [10] [always, {null: ignore}] 18 True" ] && ok "3c the JavaScript set holds its 65 rules" || bad "3c $out"

if ! command -v ruff >/dev/null 2>&1; then
  echo "SKIP: ruff not installed — the set's codes were not read against it (TD-330)."
  echo; echo "$PASS passed, $FAIL failed (1 skipped)"
  [ -n "${CI:-}" ] && exit 1
  exit "$((FAIL > 0))"
fi
# 4. ruff knows every code as stable, and --expand prints a family's codes and no preview one
out=$(got '
import os
d = tomllib.load(open("files/lint/python-2027-01.toml", "rb"))
r = lint.Ruff(os.getcwd(), d, {"drops": [], "tiers": lint.cadence_config.LINT_TIERS})
have, said = r.enabled("--select", ",".join(d["rule"]))
print(*sorted(set(d["rule"]) - set(have)), said)' | xargs)
[ -z "$out" ] && ok "4 the installed ruff has every code of the set, and warns of none" || bad "4 $out"
out=$(python3 files/scripts/lint.py --expand BLE E9)
[ "$out" = "BLE001  blind-except
E902  io-error" ] && ok "4b --expand prints each family's codes" || bad "4b $out"
out=$(python3 files/scripts/lint.py --expand NOPE 2>&1); rc=$?
[ "$rc" = 2 ] && grep -q "NOPE" <<< "$out" && ok "4c --expand of no family fails, naming it" || bad "4c rc=$rc $out"

echo; echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
