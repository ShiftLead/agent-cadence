#!/usr/bin/env bash
# cadence_config.py — the one reader of the cadence's settings (TD-096, cadence §9.18).
# Precedence env > repo > machine > default; a file that cannot be read is an error, never a
# silent default; --check names a key nothing reads. And the parity pair (cadence §7.9): the
# reader's KEYS, the seed docs/cadence.toml and §9.18 name the same keys with the same defaults.
# Offline; HOME, XDG_CONFIG_HOME and AGENT_CADENCE_REG_DIR all point into a temp dir.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$DC/files/scripts/cadence_config.py"
SEED="$DC/files/docs/cadence.toml"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$AGENT_CADENCE_REG_DIR"
unset CADENCE_REVIEW_MODEL CADENCE_SWEEP_MODEL CADENCE_FACT_CHECK_MODEL CADENCE_DESIGN_ROUNDS CADENCE_DESIGN_ROUNDS_WIDE CADENCE_DESIGN_HOLD_ROUNDS
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

R="$TMP/repo"; mkdir -p "$R/docs/sub"; git init -q "$R"
get() { (cd "$R/docs/sub" && python3 "$SCRIPT" get "$@" 2>"$TMP/err"); }

# 1. no file anywhere: the defaults, from anywhere in the repo
v=$(get review-model); rc=$?
[ "$rc" = 0 ] && [ "$v" = sonnet ] && ok "1 no file: review-model is the default" || bad "1 got rc=$rc '$v'"
python3 "$SCRIPT" --repo "$R" | grep -q '^review-model *sonnet *(default)' \
  && ok "1b the listing names the default as the source" || bad "1b $(python3 "$SCRIPT" --repo "$R")"

# 2. the seed as shipped parses, is clean, and changes nothing
cp "$SEED" "$R/docs/cadence.toml"
v=$(get review-model); rc=$?
[ "$rc" = 0 ] && [ "$v" = sonnet ] && python3 "$SCRIPT" --repo "$R" --check >/dev/null \
  && ok "2 the shipped seed reads clean" || bad "2 rc=$rc '$v' $(cat "$TMP/err")"

# 3. the machine file over the default, the repo file over the machine
printf 'review-model = "machine-model"\nsweep-model = "machine-sweep"\n' > "$AGENT_CADENCE_REG_DIR/cadence.toml"
printf '# why: a test\nreview-model = "repo-model"\n' > "$R/docs/cadence.toml"
[ "$(get review-model)" = repo-model ] && [ "$(get sweep-model)" = machine-sweep ] \
  && ok "3 repo over machine over default" || bad "3 $(get review-model) $(get sweep-model)"
python3 "$SCRIPT" --repo "$R" --json | python3 -c '
import json,sys; d=json.load(sys.stdin)
assert d["review-model"]["from"]=="docs/cadence.toml", d
assert d["sweep-model"]["from"].endswith("/reg/cadence.toml"), d' \
  && ok "3b --json names each value's source" || bad "3b"

# 4. env over everything; an empty env value is unset
[ "$(CADENCE_REVIEW_MODEL=env-model get review-model)" = env-model ] \
  && [ "$(CADENCE_REVIEW_MODEL= get review-model)" = repo-model ] \
  && ok "4 CADENCE_REVIEW_MODEL wins; empty is unset" || bad "4"

# 5. no AGENT_CADENCE_REG_DIR: the machine file is under XDG_CONFIG_HOME/agent-cadence
mkdir -p "$XDG_CONFIG_HOME/agent-cadence"; printf 'sweep-model = "xdg-sweep"\n' > "$XDG_CONFIG_HOME/agent-cadence/cadence.toml"
[ "$(cd "$R" && env -u AGENT_CADENCE_REG_DIR python3 "$SCRIPT" get sweep-model)" = xdg-sweep ] \
  && ok "5 machine file falls back to XDG_CONFIG_HOME/agent-cadence" || bad "5"
rm -f "$AGENT_CADENCE_REG_DIR/cadence.toml"

# 6. a key nothing reads: get still answers, --check names it and fails
printf 'review-model = "repo-model"\ncolour = "blue"\n' > "$R/docs/cadence.toml"
out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
[ "$(get review-model)" = repo-model ] && [ "$rc" = 1 ] && grep -q "unknown key 'colour'" <<< "$out" \
  && ok "6 --check names an unknown key" || bad "6 rc=$rc '$out'"

# 7. a file that is not TOML: an error naming it, never the default
printf 'review-model: sonnet\n' > "$R/docs/cadence.toml"
v=$(get review-model); rc=$?
[ "$rc" = 2 ] && [ -z "$v" ] && grep -q 'docs/cadence.toml' "$TMP/err" \
  && ok "7 bad TOML is exit 2 naming the file" || bad "7 rc=$rc '$v' $(cat "$TMP/err")"

# 8. a value of the wrong type
printf 'review-model = 3\n' > "$R/docs/cadence.toml"
v=$(get review-model); rc=$?; python3 "$SCRIPT" --repo "$R" --check >/dev/null; crc=$?
[ "$rc" = 2 ] && [ "$crc" = 1 ] && grep -q 'non-empty string' "$TMP/err" \
  && ok "8 a non-string value is an error, and --check fails" || bad "8 rc=$rc crc=$crc"

# 9. a key no tool knows, asked for
get no-such-key >/dev/null; rc=$?
[ "$rc" = 2 ] && grep -q "unknown key 'no-such-key'" "$TMP/err" && ok "9 get of an unknown key is exit 2" || bad "9 rc=$rc"

# 11. Python < 3.11 (no tomllib): a file of comments alone reads as no settings;
#     a file with a setting in it is exit 2 naming the version — never a silent default
old() { (cd "$R" && python3 -c 'import sys, runpy; sys.modules["tomllib"] = None; sys.argv = sys.argv[1:]; runpy.run_path(sys.argv[0], run_name="__main__")' "$SCRIPT" get review-model 2>"$TMP/err"); }
grep "^#" "$SEED" > "$R/docs/cadence.toml"
v=$(old); rc=$?
[ "$rc" = 0 ] && [ "$v" = sonnet ] && ok "11 no tomllib, comments alone: the defaults answer" || bad "11 rc=$rc '$v' $(cat "$TMP/err")"
printf '# why\nreview-model = "opus"\n' > "$R/docs/cadence.toml"
v=$(old); rc=$?
[ "$rc" = 2 ] && [ -z "$v" ] && grep -q 'Python >= 3.11' "$TMP/err" && ok "11b no tomllib, a file with a setting: exit 2 naming the version" || bad "11b rc=$rc '$v' $(cat "$TMP/err")"
rm "$R/docs/cadence.toml"

# 12. an env value of blanks is unset; an explicit --repo that is not a repo is exit 2
[ "$(CADENCE_REVIEW_MODEL='  ' get review-model)" = sonnet ] && ok "12 a blank CADENCE_REVIEW_MODEL is unset" || bad "12 blank env"
python3 "$SCRIPT" --repo "$TMP/nowhere" get review-model >/dev/null 2>"$TMP/err"; rc=$?
[ "$rc" = 2 ] && grep -q 'not a git repository' "$TMP/err" && ok "12b --repo naming no repo: exit 2, not the defaults" || bad "12b rc=$rc $(cat "$TMP/err")"

# 13. the opt-out tables (TD-096 slice 2): the repo's file only, each value an ADR string
printf '[not-adopted]\n"§4" = "docs/decisions/0001.md"\n[skip-seed]\n"docs/claude-memory/MEMORY.md" = "docs/decisions/0001.md"\n' > "$R/docs/cadence.toml"
python3 "$SCRIPT" --repo "$R" --check >/dev/null && [ "$(get review-model)" = sonnet ] \
  && ok "13 [not-adopted]/[skip-seed] in the repo's file: no problem, and settings still resolve" || bad "13 $(python3 "$SCRIPT" --repo "$R" --check)"
cp "$R/docs/cadence.toml" "$AGENT_CADENCE_REG_DIR/cadence.toml"; printf '[not-adopted]\n"§4" = 4\n' > "$R/docs/cadence.toml"
out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
[ "$rc" = 1 ] && grep -q "is the repo's decision" <<< "$out" && grep -q "must name its ADR as a string" <<< "$out" \
  && ok "13b --check: an opt-out in the machine file, and an ADR that is not a string" || bad "13b rc=$rc $out"
out=$(python3 "$SCRIPT" opt-outs --repo "$R" | tr '\037' '|')
grep -q '^warn|docs/cadence.toml: \[not-adopted\] "§4" must name its ADR as a string' <<< "$out" && ! grep -q '^not-adopted' <<< "$out" \
  && ok "13c opt-outs: the machine file's table is never read, a bad entry is a warn line" || bad "13c $out"
rm -f "$AGENT_CADENCE_REG_DIR/cadence.toml" "$R/docs/cadence.toml"
python3 "$SCRIPT" opt-outs >/dev/null 2>&1; [ $? = 2 ] && ok "13d opt-outs without --repo: exit 2" || bad "13d"

# 14. post-sync (TD-113) is retired (TD-169): --check names it as retired in either file, never as
# an unknown key; get no longer knows it
printf '# why: the wheel copy\npost-sync = "scripts/vendor.sh v1"\n' > "$R/docs/cadence.toml"
out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
[ "$rc" = 1 ] && grep -q "docs/cadence.toml: post-sync is retired — .*TD-169.*; delete the line" <<< "$out" && ! grep -q "unknown key 'post-sync'" <<< "$out" \
  && ok "14 --check: post-sync in the repo's file is named as retired" || bad "14 rc=$rc $out"
get post-sync >/dev/null; rc=$?
[ "$rc" = 2 ] && grep -q "unknown key 'post-sync'" "$TMP/err" && ok "14b get post-sync: no longer a key, exit 2" || bad "14b rc=$rc $(cat "$TMP/err")"
[ "$(get review-model)" = sonnet ] && ok "14c a retired key in the file does not stop another key resolving" || bad "14c $(get review-model)"
rm -f "$R/docs/cadence.toml"
printf 'post-sync = "make vendor"\n' > "$AGENT_CADENCE_REG_DIR/cadence.toml"
out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
[ "$rc" = 1 ] && grep -q "cadence.toml: post-sync is retired" <<< "$out" && ok "14d --check: post-sync in the machine file is named as retired too" || bad "14d rc=$rc $out"
rm -f "$AGENT_CADENCE_REG_DIR/cadence.toml"
# 14f. ledger-ids-host (TD-124): a repo key with a vocabulary — on or off, anything else flagged
printf 'ledger-ids-host = "off"\n' > "$R/docs/cadence.toml"
[ "$(get ledger-ids-host)" = off ] && python3 "$SCRIPT" --repo "$R" --check >/dev/null \
  && ok "14f ledger-ids-host = off: read and clean" || bad "14f $(python3 "$SCRIPT" --repo "$R" --check)"
printf 'ledger-ids-host = "maybe"\n' > "$R/docs/cadence.toml"
out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
[ "$rc" = 1 ] && grep -q "ledger-ids-host must be one of on, off" <<< "$out" \
  && ok "14g --check flags a ledger-ids-host that is neither on nor off" || bad "14g rc=$rc $out"
rm -f "$R/docs/cadence.toml"
# 14h. [precheck-paths] (TD-155): a table of the repo's file, globs -> a non-empty command
printf 'precheck = "make test"\n[precheck-paths]\n"docs/technical_debt*.md docs/user_attention*.md" = "make ledger-check"\n' > "$R/docs/cadence.toml"
python3 "$SCRIPT" --repo "$R" --check >/dev/null \
  && PYTHONPATH="$DC/files/scripts" python3 -c 'import cadence_config as c, sys; e = c.precheck_paths(c.sources(sys.argv[1]))
assert e == [(["docs/technical_debt*.md", "docs/user_attention*.md"], "make ledger-check")], e' "$R" \
  && ok "14h [precheck-paths] in the repo's file: --check clean, read as (globs, command)" || bad "14h $(python3 "$SCRIPT" --repo "$R" --check)"
cp "$R/docs/cadence.toml" "$AGENT_CADENCE_REG_DIR/cadence.toml"
printf '[precheck-paths]\n"docs/*.md" = ""\n" " = "x"\n' > "$R/docs/cadence.toml"
out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
[ "$rc" = 1 ] && grep -q "reg/cadence.toml: \[precheck-paths\] is the repo's decision" <<< "$out" \
  && [ "$(grep -c "must name globs and map them to a non-empty command" <<< "$out")" = 2 ] \
  && ok "14i --check: [precheck-paths] in the machine file, an empty command and an empty glob list" || bad "14i rc=$rc $out"
rm -f "$R/docs/cadence.toml" "$AGENT_CADENCE_REG_DIR/cadence.toml"

# 14j. [lint] (TD-330): the set a repo takes, its keys checked, its defaults filled in, read from a file's text too
lint_out() { printf '[lint]\n%s\n' "$1" > "$R/docs/cadence.toml"; out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?; }
lint_out 'set = "2026-12"
[lint.drop]
"B008" = "a test"
"F401 @ **/__init__.py" = "a test"'
[ "$rc" = 0 ] && PYTHONPATH="$DC/files/scripts" python3 -c 'import cadence_config as c, sys; e = c.lint_settings(c.sources(sys.argv[1]))
assert e == {"set": "2026-12", "none-why": None, "clean-up": "on", "clean-up-why": None, "tiers": ["bug", "dead", "types", "complexity", "style"], "type-checker": "off", "skip": [],
  "exempt": ["tests/**", "**/test_*.py", "**/conftest.py"], "drops": [("B008", None, "a test"), ("F401", "**/__init__.py", "a test")]}, e
assert c.lint_from_text(open(sys.argv[1] + "/docs/cadence.toml").read()) == e
assert c.lint_from_text("precheck = \"x\"") is None
assert c.lint_from_text("[lint]\nset = \"2026-12\"\ntiers = \"all\"")["tiers"] == list(c.LINT_TIERS)
for bad in ("[lint", "[lint]\nset = \"2026-12\"\ntiers = \"bugs\""):
    try: c.lint_from_text(bad)
    except c.ConfigError: pass
    else: raise AssertionError(bad)' "$R" \
  && ok "14j [lint] reads with its defaults, from the file and from text" || bad "14j rc=$rc $out"
lint_bad() { lint_out "$2"; [ "$rc" = 1 ] && grep -qF -- "$3" <<< "$out" && ok "$1" || bad "$1: rc=$rc $out"; }
S='set = "2026-12"'
lint_bad "14k --check: no set" 'skip = []' '[lint] has no `set`: name a generation (2026-12'
lint_bad "14k a set this payload does not hold" 'set = "2020-01"' "no lint set '2020-01'"
lint_bad "14k set = none with no reason" 'set = "none"' 'needs its reason in `none-why`'
lint_bad "14k the clean-up off with no reason (TD-425)" "$S
clean-up = \"off\"" 'clean-up = "off" needs its reason in `clean-up-why`, a non-empty string'
lint_bad "14k or with an empty one" "$S
clean-up = \"off\"
clean-up-why = \" \"" 'needs its reason in `clean-up-why`'
lint_bad "14k or with one that is no string" "$S
clean-up = \"off\"
clean-up-why = 5" 'needs its reason in `clean-up-why`'
lint_bad "14k a clean-up that is neither on nor off" "$S
clean-up = false" 'clean-up must be on or off, not False'
lint_out "$S
clean-up = \"off\"
clean-up-why = \"a test\""; [ "$rc" = 0 ] && ok "14k3 the clean-up off with its reason is clean" || bad "14k3 rc=$rc $out"
lint_out "$S
clean-up = \"on\""; [ "$rc" = 0 ] && ok "14k4 and on, which needs none" || bad "14k4 rc=$rc $out"
lint_bad "14k an unknown key" "$S
colour = 1" "[lint] unknown key 'colour'"
lint_bad "14k an unknown tier" "$S
tiers = \"bug, bugs\"" '[lint] tiers must be "all" or'
lint_bad "14k the type checker, with a set that holds none (TD-333)" "$S
type-checker = \"on\"" 'the set 2026-12 holds no type checker; the first that does is 2027-01'
lint_out 'set = "2027-01"
type-checker = "on"'; [ "$rc" = 0 ] && ok "14k2 and with one that holds it" || bad "14k2 rc=$rc $out"
lint_bad "14k a skip that is no list" "$S
skip = \"a/**\"" "skip must be a list of glob strings"
lint_bad "14k a drop of a code the set does not hold" "$S
drop = { \"T201\" = \"x\" }" "the set 2026-12 holds no T201"
lint_bad "14k a drop with no reason" "$S
drop = { \"B008\" = \"\" }" "'B008' needs its reason"
lint_bad "14k a drop with an empty glob" "$S
drop = { \"B008 @ \" = \"x\" }" 'must be a code, or "<code> @ <glob>"'
lint_bad "14k a drop of RUF100, with a glob or without" "$S
drop = { \"RUF100 @ src/**\" = \"x\" }" "RUF100 is always on and cannot be dropped"
lint_out 'set = "none"
none-why = "x"'
[ "$rc" = 0 ] && ok "14l set = none with its reason is clean" || bad "14l $out"
mv "$R/docs/cadence.toml" "$AGENT_CADENCE_REG_DIR/cadence.toml"
out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
[ "$rc" = 1 ] && grep -q "\[lint\] is the repo's decision" <<< "$out" && ok "14m [lint] in the machine's file is flagged" || bad "14m $out"
rm -f "$AGENT_CADENCE_REG_DIR/cadence.toml"

# 10. parity (cadence §7.9): KEYS ↔ the seed's commented lines ↔ §9.18, key and default
# (the repo's own keys — REPO_KEYS, no default — are shown in the seed as an example, 10c; so is a
# KEYS key with no default of its own, fact-check-model, 10e)
keys=$(PYTHONPATH="$DC/files/scripts" python3 -c 'import cadence_config as c; [print(k, d) for k,(d,_) in c.KEYS.items() if d is not None]')
rkeys=$(PYTHONPATH="$DC/files/scripts" python3 -c 'import cadence_config as c; [print(k) for k in c.REPO_KEYS]')
nkeys=$(PYTHONPATH="$DC/files/scripts" python3 -c 'import cadence_config as c; [print(k) for k,(d,_) in c.KEYS.items() if d is None]')
seed=$(sed -n 's/^# *\([a-z-]*\) = "\(.*\)"$/\1 \2/p' "$SEED" | grep -vF -f <(sed 's/$/ /' <<< "$rkeys"$'\n'"$nkeys"))
[ -n "$keys" ] && [ "$keys" = "$seed" ] && ok "10 the seed lists exactly KEYS with their defaults" || bad "10 KEYS='$keys' seed='$seed'"
rule=$(python3 "$DC/files/scripts/cadence_rule.py" --whole 9.18)
miss=""; while read -r k d; do grep -qF "\`$k\`" <<< "$rule" && grep -qF "default \`$d\`" <<< "$rule" || miss+=" $k"; done <<< "$keys"
[ -z "$miss" ] && ok "10b §9.18 names every key and its default" || bad "10b §9.18 lacks:$miss"
miss=""; while read -r k; do grep -qE "^# *$k = " "$SEED" && grep -qF "\`$k\`" <<< "$rule" || miss+=" $k"; done <<< "$rkeys"
[ -n "$rkeys" ] && [ -z "$miss" ] && ok "10c the seed and §9.18 name every repo key (REPO_KEYS)" || bad "10c lacks:$miss"
miss=""; while read -r k; do grep -qE "^# *$k = " "$SEED" && grep -qF "\`$k\`" <<< "$rule" || miss+=" $k"; done <<< "$nkeys"
[ -n "$nkeys" ] && [ -z "$miss" ] && ok "10e the seed and §9.18 name every KEYS key with no default of its own" || bad "10e lacks:$miss"
mkeys=$(PYTHONPATH="$DC/files/scripts" python3 -c 'import cadence_config as c; [print(k) for k in c.MACHINE_KEYS]')
miss=""; while read -r k; do grep -qF "\`$k\`" <<< "$rule" && ! grep -qE "^$k *=" "$SEED" || miss+=" $k"; done <<< "$mkeys"
[ -n "$mkeys" ] && [ -z "$miss" ] && ok "10d §9.18 names every machine key (MACHINE_KEYS), and the repo seed never sets one" || bad "10d lacks:$miss"

# 11. a machine key (TD-126): the machine's file only — never env, never the repo's file
rm -f "$R/docs/cadence.toml" "$AGENT_CADENCE_REG_DIR/cadence.toml"
get layers; rc=$?
[ "$rc" = 1 ] && ok "11 layers unset: get exits 1, no default" || bad "11 rc=$rc"
printf '[[layers]]\npath = "~/mine/p.md"\n[[layers]]\npath = "/abs/theirs.md"\nref = "v1"\n' > "$AGENT_CADENCE_REG_DIR/cadence.toml"
v=$(get layers); rc=$?
[ "$rc" = 0 ] && [ "$v" = '[{"path": "~/mine/p.md"}, {"path": "/abs/theirs.md", "ref": "v1"}]' ] \
  && ok "11b layers from the machine's file, in order, as JSON" || bad "11b rc=$rc '$v' $(cat "$TMP/err")"
v=$(CADENCE_LAYERS='[{"path": "/x"}]' get layers)
[ "$v" = '[{"path": "~/mine/p.md"}, {"path": "/abs/theirs.md", "ref": "v1"}]' ] && ok "11c CADENCE_LAYERS is not read" || bad "11c '$v'"
printf '[[layers]]\npath = "/repo/says.md"\n' > "$R/docs/cadence.toml"
v=$(get layers); out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
[ "$v" = '[{"path": "~/mine/p.md"}, {"path": "/abs/theirs.md", "ref": "v1"}]' ] && [ "$rc" = 1 ] \
  && grep -q "docs/cadence.toml: layers is the person's, not the repo's" <<< "$out" \
  && ok "11d a repo's file naming layers is not read, and --check names it" || bad "11d '$v' rc=$rc $out"
rm -f "$R/docs/cadence.toml"
f11e=0
for bad_value in 'layers = "~/p.md"' 'layers = []' 'layers = [{path = "rel/p.md"}]' 'layers = [{path = "/p.md", ref = ""}]' \
                 'layers = [{path = "/p.md", ref = "--upload-pack=x"}]' 'layers = [{path = "/p.md", branch = "main"}]' 'layers = ["/p.md"]'; do
    echo "$bad_value" > "$AGENT_CADENCE_REG_DIR/cadence.toml"
    out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
    get layers >/dev/null; grc=$?
    [ "$rc" = 1 ] && grep -q ": layers " <<< "$out" && [ "$grc" = 2 ] || { bad "11e $bad_value: check rc=$rc get rc=$grc $out"; f11e=1; }
done
[ "$f11e" = 0 ] && ok "11e a malformed layers value: --check names it, get exits 2"
rm -f "$AGENT_CADENCE_REG_DIR/cadence.toml"
# 11f publish-names (TD-090), the person's too: the machine's file only, a list of names
printf 'publish-names = ["Jordan", "acme-corp"]\n' > "$AGENT_CADENCE_REG_DIR/cadence.toml"
printf 'publish-names = ["repo-says"]\n' > "$R/docs/cadence.toml"
v=$(CADENCE_PUBLISH_NAMES='["env-says"]' get publish-names); out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
[ "$v" = '["Jordan", "acme-corp"]' ] && [ "$rc" = 1 ] && grep -q "docs/cadence.toml: publish-names is the person's, not the repo's" <<< "$out" \
  && ok "11f publish-names: the machine's file only — never env, never a repo's file (--check names it)" || bad "11f '$v' rc=$rc $out"
rm -f "$R/docs/cadence.toml" "$AGENT_CADENCE_REG_DIR/cadence.toml"

# 11g' suite-promote-after (TD-328), the person's too: the machine's file only, a whole number of 1 or more;
#      and precheck-paths-suite, a repo key of on | off
printf 'suite-promote-after = 30\n' > "$AGENT_CADENCE_REG_DIR/cadence.toml"
printf 'suite-promote-after = 5\nprecheck-paths-suite = "on"\n' > "$R/docs/cadence.toml"
v=$(CADENCE_SUITE_PROMOTE_AFTER=1 get suite-promote-after); p=$(get precheck-paths-suite)
out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
printf 'suite-promote-after = 0\n' > "$AGENT_CADENCE_REG_DIR/cadence.toml"; printf 'precheck-paths-suite = "maybe"\n' > "$R/docs/cadence.toml"
out2=$(python3 "$SCRIPT" --repo "$R" --check); rc2=$?
[ "$v" = 30 ] && [ "$p" = on ] && [ "$rc" = 1 ] && grep -q "docs/cadence.toml: suite-promote-after is the person's, not the repo's" <<< "$out" \
  && ! grep -q "precheck-paths-suite" <<< "$out" && [ "$rc2" = 1 ] && grep -q "suite-promote-after must be a whole number of 1 or more" <<< "$out2" \
  && grep -q "precheck-paths-suite must be one of on, off" <<< "$out2" \
  && ok "11g' suite-promote-after: the machine's only, a count; precheck-paths-suite: the repo's, on or off" || bad "11g' v=$v p=$p rc=$rc $out / rc2=$rc2 $out2"
rm -f "$R/docs/cadence.toml" "$AGENT_CADENCE_REG_DIR/cadence.toml"

# 11g host-alias (TD-240), the person's too: the machine's file only, one token; host_name() reads
#     $CADENCE_HOST, then it, then nothing — never the machine's own name
printf 'host-alias = "box-1"\n' > "$AGENT_CADENCE_REG_DIR/cadence.toml"
printf 'host-alias = "repo-says"\n' > "$R/docs/cadence.toml"
v=$(CADENCE_HOST_ALIAS=env-says get host-alias); out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
[ "$v" = box-1 ] && [ "$rc" = 1 ] && grep -q "docs/cadence.toml: host-alias is the person's, not the repo's" <<< "$out" \
  && ok "11g host-alias: the machine's file only — never env, never a repo's file (--check names it)" || bad "11g '$v' rc=$rc $out"
rm -f "$R/docs/cadence.toml"
hn() { (cd "$R" && PYTHONPATH="$DC/files/scripts" python3 -c 'import cadence_config as c; print(c.host_name())' 2>"$TMP/err"); }
a=$(hn); b=$(CADENCE_HOST='my box' hn)
printf 'host-alias = "a b"\n' > "$AGENT_CADENCE_REG_DIR/cadence.toml"; c=$(hn); cerr=$(cat "$TMP/err")
out=$(python3 "$SCRIPT" --check); rc=$?
rm -f "$AGENT_CADENCE_REG_DIR/cadence.toml"; d=$(hn)
[ "$a" = box-1 ] && [ "$b" = my-box ] && [ "$c" = None ] && grep -q "host-alias ignored" <<< "$cerr" && [ "$rc" = 1 ] \
  && grep -q "host-alias must be one token" <<< "$out" && [ "$d" = None ] \
  && ok "11h host_name(): \$CADENCE_HOST (made a token), else host-alias, else None; a bad alias is None with a warning, and --check names it" \
  || bad "11h a='$a' b='$b' c='$c' d='$d' err='$cerr' rc=$rc $out"

# 11i grok-homes (TD-301), the person's too: the machine's file only, absolute or ~/ paths and globs
printf 'grok-homes = ["~/.config/grok-*", "/srv/grok"]\n' > "$AGENT_CADENCE_REG_DIR/cadence.toml"
printf 'grok-homes = ["/repo/says"]\n' > "$R/docs/cadence.toml"
v=$(CADENCE_GROK_HOMES='["/env/says"]' get grok-homes); out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
[ "$v" = '["~/.config/grok-*", "/srv/grok"]' ] && [ "$rc" = 1 ] && grep -q "docs/cadence.toml: grok-homes is the person's, not the repo's" <<< "$out" \
  && ok "11i grok-homes: the machine's file only — never env, never a repo's file (--check names it)" || bad "11i '$v' rc=$rc $out"
rm -f "$R/docs/cadence.toml"
f11j=0
for bad_value in '"~/.config/grok-a"' '["rel/grok"]' '[""]' '[3]'; do
    echo "grok-homes = $bad_value" > "$AGENT_CADENCE_REG_DIR/cadence.toml"
    out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
    get grok-homes >/dev/null; grc=$?
    [ "$rc" = 1 ] && grep -q ": grok-homes " <<< "$out" && [ "$grc" = 2 ] || { bad "11j $bad_value: check rc=$rc get rc=$grc $out"; f11j=1; }
done
[ "$f11j" = 0 ] && ok "11j a malformed grok-homes value: --check names it, get exits 2"
rm -f "$AGENT_CADENCE_REG_DIR/cadence.toml"

# 12. TD-134's thresholds: the default, a repo value (integer or string), a machine value, an invalid value
rm -f "$R/docs/cadence.toml" "$AGENT_CADENCE_REG_DIR/cadence.toml"
for kd in sweep-every:10 deep-sweep-every:30 pr-stale-days:2 escalate-overdue-days:14 board-size-warn:15; do
  k=${kd%%:*}; dflt=${kd#*:}
  v=$(get "$k"); [ "$v" = "$dflt" ] || bad "12 $k default: '$v'"
  printf '%s = 7\n' "$k" > "$R/docs/cadence.toml"; v=$(get "$k"); [ "$v" = 7 ] || bad "12 $k repo integer: '$v'"
  printf '%s = "8"\n' "$k" > "$R/docs/cadence.toml"; v=$(get "$k"); [ "$v" = 8 ] || bad "12 $k repo string: '$v'"
  rm "$R/docs/cadence.toml"; printf '%s = 9\n' "$k" > "$AGENT_CADENCE_REG_DIR/cadence.toml"; v=$(get "$k"); [ "$v" = 9 ] || bad "12 $k machine: '$v'"
  rm "$AGENT_CADENCE_REG_DIR/cadence.toml"
  for badv in 0 '"x"' 1.5 true '"-3"'; do
    printf '%s = %s\n' "$k" "$badv" > "$R/docs/cadence.toml"
    out=$(cd "$R" && python3 "$SCRIPT" --check 2>&1); rc=$?
    [ $rc = 1 ] && [[ "$out" == *"$k must be a whole number of 1 or more"* ]] || bad "12 $k --check $badv: rc=$rc $out"
    get "$k" >/dev/null; [ $? = 2 ] || bad "12 $k get of $badv did not exit 2"
  done
  rm "$R/docs/cadence.toml"
done
[ "$FAIL" = 0 ] && ok "12 each threshold: its default, a repo integer and string, a machine value, and five invalid values flagged"

# 15. TD-203: review-model is an ordered list, fact-check-model falls back to its head, and the
# design review rounds' caps are whole numbers
rm -f "$R/docs/cadence.toml" "$AGENT_CADENCE_REG_DIR/cadence.toml"
[ "$(get review-model --first)" = sonnet ] && [ "$(get fact-check-model)" = sonnet ] \
  && [ "$(get design-rounds)" = 4 ] && [ "$(get design-rounds-wide)" = 6 ] \
  && ok "15 no file: --first is sonnet, fact-check-model falls back to it, caps 4 and 6" || bad "15 defaults"
printf 'review-model = " haiku ,fable"\n' > "$R/docs/cadence.toml"
[ "$(get review-model)" = "haiku, fable" ] && [ "$(get review-model --first)" = haiku ] \
  && [ "$(get fact-check-model)" = haiku ] && python3 "$SCRIPT" --repo "$R" --check >/dev/null \
  && python3 "$SCRIPT" --repo "$R" --json | python3 -c 'import json,sys; d=json.load(sys.stdin)["fact-check-model"]; assert d == {"value": "haiku", "from": "first review-model, docs/cadence.toml"}, d' \
  && ok "15b a list: get prints it in order, --first its head, fact-check-model the head (and says so)" \
  || bad "15b '$(get review-model)' '$(get review-model --first)' '$(get fact-check-model)'"
printf 'review-model = "opus"\n' > "$R/docs/cadence.toml"
[ "$(get review-model)" = opus ] && [ "$(get review-model --first)" = opus ] && ok "15c a single value is unchanged" || bad "15c"
[ "$(CADENCE_REVIEW_MODEL='sonnet,fable' get review-model)" = "sonnet, fable" ] \
  && [ "$(CADENCE_REVIEW_MODEL='sonnet,fable' get fact-check-model)" = sonnet ] \
  && ok "15d CADENCE_REVIEW_MODEL takes a list" || bad "15d"
printf 'review-model = "opus"\nfact-check-model = "gemini/gemini-2.5-flash"\ndesign-rounds = 3\ndesign-rounds-wide = "5"\n' > "$AGENT_CADENCE_REG_DIR/cadence.toml"
[ "$(get fact-check-model)" = gemini/gemini-2.5-flash ] && [ "$(get design-rounds)" = 3 ] && [ "$(get design-rounds-wide)" = 5 ] \
  && [ "$(CADENCE_FACT_CHECK_MODEL=haiku get fact-check-model)" = haiku ] \
  && ok "15e fact-check-model as <adapter>/<model>, and both caps, from a file; the env wins" || bad "15e $(cat "$TMP/err")"
rm -f "$AGENT_CADENCE_REG_DIR/cadence.toml"
f15f=0
for bad_line in 'review-model = "sonnet,"' 'review-model = ",sonnet"' 'review-model = "sonnet,,fable"' 'review-model = "son net"' \
                'fact-check-model = "a/b/c"' 'fact-check-model = "sonnet, fable"' 'fact-check-model = "/x"' 'fact-check-model = "gemini/ x"'; do
    k=${bad_line%% *}
    echo "$bad_line" > "$R/docs/cadence.toml"
    out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
    get "$k" >/dev/null; grc=$?
    [ "$rc" = 1 ] && grep -q "docs/cadence.toml: $k must be" <<< "$out" && [ "$grc" = 2 ] && grep -q "$k must be" "$TMP/err" \
      || { bad "15f $bad_line: check rc=$rc get rc=$grc $out"; f15f=1; }
done
[ "$f15f" = 0 ] && ok "15f a malformed list or fact-check model: --check and get both name the key"
for badv in 0 '"x"' 1.5; do
    printf 'design-rounds = %s\ndesign-rounds-wide = %s\n' "$badv" "$badv" > "$R/docs/cadence.toml"
    out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
    [ "$rc" = 1 ] && grep -q "design-rounds must be a whole number" <<< "$out" && grep -q "design-rounds-wide must be a whole number" <<< "$out" \
      || bad "15g $badv: rc=$rc $out"
done
rm -f "$R/docs/cadence.toml"
(cd "$R" && python3 "$SCRIPT" get sweep-model --first >/dev/null 2>&1); [ $? = 2 ] && ok "15h --first with any key but review-model is a usage error" || bad "15h"

# 16. TD-204: review-outcomes, on | off, default off
rm -f "$R/docs/cadence.toml" "$AGENT_CADENCE_REG_DIR/cadence.toml"
[ "$(get review-outcomes)" = off ] && ok "16 review-outcomes unset: off" || bad "16 '$(get review-outcomes)'"
printf 'review-outcomes = "ON"\n' > "$R/docs/cadence.toml"
[ "$(get review-outcomes)" = on ] && python3 "$SCRIPT" --repo "$R" --check >/dev/null \
  && ok "16b the repo's on (any case) reads as on, and --check is clean" || bad "16b '$(get review-outcomes)'"
printf 'review-outcomes = "yes"\n' > "$R/docs/cadence.toml"
out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
[ "$rc" != 0 ] && grep -q "review-outcomes" <<< "$out" && grep -q "must be on or off" <<< "$out" \
  && ok "16c a value that is not on or off: --check names it and fails" || bad "16c rc=$rc '$out'"
rm -f "$R/docs/cadence.toml"

# 17. TD-281: design-hold-rounds, a whole number of 2 or more, default 3
rm -f "$R/docs/cadence.toml" "$AGENT_CADENCE_REG_DIR/cadence.toml"
[ "$(get design-hold-rounds)" = 3 ] && ok "17 design-hold-rounds unset: 3" || bad "17 '$(get design-hold-rounds)'"
printf 'design-hold-rounds = 2\n' > "$R/docs/cadence.toml"
[ "$(get design-hold-rounds)" = 2 ] && python3 "$SCRIPT" --repo "$R" --check >/dev/null \
  && ok "17b design-hold-rounds = 2 (an integer): read and clean" || bad "17b '$(get design-hold-rounds)'"
f17c=0
for badv in 1 0 '"x"' 1.5; do
    printf 'design-hold-rounds = %s\n' "$badv" > "$R/docs/cadence.toml"
    out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
    get design-hold-rounds >/dev/null; grc=$?
    [ "$rc" = 1 ] && grep -q "design-hold-rounds must be a whole number of 2 or more" <<< "$out" && [ "$grc" = 2 ] \
      || { bad "17c $badv: check rc=$rc get rc=$grc $out"; f17c=1; }
done
[ "$f17c" = 0 ] && ok "17c a design-hold-rounds under 2, or not a whole number: --check and get both refuse it"

# 18. TD-281: [far-reaching], the repo's file only: paths (a list of globs) and note (a string)
printf '[far-reaching]\npaths = ["docs/briefs/**", "docs/glossary.md"]\nnote = "the org schema"\n' > "$R/docs/cadence.toml"
python3 "$SCRIPT" --repo "$R" --check >/dev/null \
  && PYTHONPATH="$DC/files/scripts" python3 -c 'import cadence_config as c, sys; e = c.far_reaching(c.sources(sys.argv[1]))
assert e == {"paths": ["docs/briefs/**", "docs/glossary.md"], "note": "the org schema"}, e' "$R" \
  && ok "18 [far-reaching] in the repo's file: --check clean, read as paths and note" || bad "18 $(python3 "$SCRIPT" --repo "$R" --check)"
rm -f "$R/docs/cadence.toml"
PYTHONPATH="$DC/files/scripts" python3 -c 'import cadence_config as c, sys; assert c.far_reaching(c.sources(sys.argv[1])) is None' "$R" \
  && ok "18b no [far-reaching]: far_reaching() is None" || bad "18b"
printf '[far-reaching]\npaths = ["x"]\n' > "$AGENT_CADENCE_REG_DIR/cadence.toml"
printf '[far-reaching]\npaths = "docs/**"\nnote = 3\nglobs = ["x"]\n' > "$R/docs/cadence.toml"
out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
[ "$rc" = 1 ] && grep -q "reg/cadence.toml: \[far-reaching\] is the repo's decision" <<< "$out" \
  && grep -q "\[far-reaching\] paths must be a list of glob strings" <<< "$out" \
  && grep -q "\[far-reaching\] note must be a string" <<< "$out" \
  && grep -q "\[far-reaching\] unknown key 'globs'" <<< "$out" \
  && ! PYTHONPATH="$DC/files/scripts" python3 -c 'import cadence_config as c, sys; c.far_reaching(c.sources(sys.argv[1]))' "$R" 2>/dev/null \
  && ok "18c --check: [far-reaching] in the machine file, a paths not a list, a note not a string, an unknown key; far_reaching() raises" || bad "18c rc=$rc $out"
printf '[far-reaching]\npaths = ["ok", 3]\n' > "$R/docs/cadence.toml"
out=$(python3 "$SCRIPT" --repo "$R" --check); rc=$?
[ "$rc" = 1 ] && grep -q "paths must be a list of glob strings" <<< "$out" && ok "18d a paths list holding a non-string is refused" || bad "18d rc=$rc $out"
rm -f "$R/docs/cadence.toml" "$AGENT_CADENCE_REG_DIR/cadence.toml"

# 19. how a printed command names a script (TD-467): the launcher's word in a pinned repo, else scripts/; a blank variable is none
named() { env "$@" python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import cadence_config as C; print(C.script_command("x.py"))' "$DC/files/scripts"; }
[ "$(named -u CADENCE_REPO_ROOT)" = "scripts/x.py" ] && [ "$(named CADENCE_REPO_ROOT=" ")" = "scripts/x.py" ] \
  && [ "$(named CADENCE_REPO_ROOT="$R")" = "agent-cadence run x.py" ] \
  && ok "19 script_command: both forms" || bad "19 $(named -u CADENCE_REPO_ROOT) | $(named CADENCE_REPO_ROOT="$R")"
# 19b. and no other Python script decides it: nudge_user_attention.py reads the variable for the board's path alone
got=$(cd "$DC/files/scripts" && grep -cE "(environ\.get\(|environ\[|getenv\()[\"']CADENCE_REPO_ROOT[\"']|[\"']CADENCE_REPO_ROOT[\"'] (not )?in " -- *.py | grep -v ':0$' | tr '\n' ' ')
[ "$got" = "cadence_config.py:1 nudge_user_attention.py:1 " ] \
  && ok "19b no other Python script reads CADENCE_REPO_ROOT to decide it" || bad "19b read in: $got — name a printed command with cadence_config.script_command()"
# 19c. each shell script that names the launcher's word or reads the variable is a copy of that choice (TD-476): it reads the
# variable once, by the one test for pinned, and the parity row names it, and no script that is not one.
copies_of() {  # copies_of <scripts dir>: what is wrong, one a line; last, how many copies
    local f code n=0 found=" " row; row=$(grep -F "script_command()" "$DC/files/docs/parity-pairs.md")
    while IFS= read -r f; do
        code=$(grep -vE '^[[:space:]]*#' "$1/$f"); grep -qE 'agent-cadence run|CADENCE_REPO_ROOT' <<< "$code" || continue
        n=$((n+1)); found+="$f "
        [ "$(grep -F CADENCE_REPO_ROOT <<< "$code" | grep -cF '[[ "${CADENCE_REPO_ROOT:-}" =~ [^[:space:]] ]]')" = 1 ] \
          && [ "$(grep -cF CADENCE_REPO_ROOT <<< "$code")" = 1 ] || echo "$f: another test for pinned"
        grep -qF "\`$f\`" <<< "$row" || echo "$f: not in the row of parity-pairs.md"
    done < <(cd "$1" && ls -- *.sh git-hooks/*)
    while IFS= read -r f; do [[ "$found" == *[\ /]"$f "* ]] || echo "$f: in the row, and no copy"; done \
      < <(grep -oE '`(git-hooks/[a-z-]+|[a-z_]+\.sh)`' <<< "$row" | tr -d '`' | sort -u)
    echo "$n"
}
got=$(copies_of "$DC/files/scripts")
[ "$got" = 6 ] && ok "19c the six shell copies test for pinned alike, and parity-pairs.md names each" || bad "19c $got"
# 19d. ... and 19c sees a copy however it is written
X="$TMP/copies"; cp -r "$DC/files/scripts" "$X"
printf '%s\n' "[ -z \"\$#\" ] || run='agent-cadence run x.py'" > "$X/new_one.sh"
printf '%s\n' 'echo "run ${CADENCE_REPO_ROOT:+agent-cadence run }x.py"' > "$X/new_two.sh"
sed -i 's/^if \[\[ "${CADENCE_REPO_ROOT:-}" =~ .* \]\]; then self=/# &\nif [[ -n "${CADENCE_REPO_ROOT:-}" ]]; then self=/' "$X/reap_worktrees.sh"
sed -i '/CADENCE_REPO_ROOT/d' "$X/git-hooks/pre-push"
got=$(copies_of "$X")
for want in "new_one.sh: another test" "new_one.sh: not in the row" "new_two.sh: another test" "new_two.sh: not in the row" "reap_worktrees.sh: another test" "git-hooks/pre-push: in the row, and no copy"; do
    grep -qF "$want" <<< "$got" && ok "19d $want" || bad "19d $want: $got"
done

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
