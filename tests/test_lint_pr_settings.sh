#!/usr/bin/env bash
# lint.py against a pull request's merge-base (TD-331): what lets more pass carries a `Lint-change:` trailer, and a new
# excuse gives its reason. The design is docs/plans/2026-12-17-recommended-lint-set-and-baseline.md, §2 and §4.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"

# 4. what lets more pass
recorded '[lint.drop]' '"B008" = "a test"'; own '[lint.per-file-ignores]' '"src/*" = ["T201"]' | put ruff.toml; save r; g update-ref refs/remotes/origin/main HEAD
weaker() {   # weaker NAME WORDS: fails without the trailer, passes with it
  fails "4 $1 fails" "$2" "Say why this pull request lets more pass"
  save x -m "Lint-change: a test"; run; [ "$rc" = 0 ] && says "$2" && ok "4 $1 passes with the trailer, and is listed" || bad "4 $1, with the trailer"
  g reset -q --hard origin/main
}
D='[lint.drop]'; B='"B008" = "a test"'
conf 'skip = ["vendor/**"]' "$D" "$B"; weaker "a longer skip" 'skip gains "vendor/**"'
conf 'exempt = ["tests/**", "**/test_*.py", "**/conftest.py", "x/**"]' "$D" "$B"; weaker "a longer exempt" 'exempt gains "x/**"'
conf "$D" "$B" '"B007" = "a test"'; weaker "a new drop" "drops B007"
conf "$D" "$B" '"B007 @ src/*" = "a test"'; weaker "a new drop with a glob" "drops B007 in src/*"
conf 'tiers = "bug, dead, types, complexity"' "$D" "$B"; weaker "a tier off" "turns the tier \`style\` off"
printf '[lint]\nset = "none"\nnone-why = "a test"\n' | put docs/cadence.toml; weaker "a set given up" 'set is "none", and was "2026-12"'
own '[lint.per-file-ignores]' '"src/*" = ["T201"]' '"lib/*" = ["T201"]' | put ruff.toml; weaker "a longer per-file-ignores" "ruff.toml: the root ruff config is not the merge-base's"
printf '[lint]\nignore = ["RUF100"]\nexternal = ["X"]\n[lint.per-file-ignores]\n"src/*" = ["T201"]\n' | put ruff.toml; weaker "an external" "the root ruff config is not"
own | put ruff.toml; weaker "a ruff config with nothing left to hide" "the root ruff config is not"
put docs/lint-baseline.json <<< '{"tools": {"ruff": "0.99.0"}}'; weaker "another version of ruff" "ruff moves from $VER to 0.99.0"
printf '[lint]\nselect = ["F"]\nextend-select = ["ICN001"]\nignore = ["T201"]\n[lint.per-file-ignores]\n"src/*" = ["T201"]\n' | put ruff.toml
passes "4b a select, an ignore and a code added to extend-select need no trailer"; save x; g update-ref refs/remotes/origin/main HEAD
swap ruff.toml 'extend-select = ["ICN001"]\n' ''; weaker "a code taken out of extend-select" "loses ICN001"
conf 'clean-up = "off"' 'clean-up-why = "a test"' "$D" "$B"; passes "4c2 turning the clean-up off lets nothing pass, so it needs no trailer (TD-425)"; back
conf; passes "4c nor does a drop taken away"; back
printf 'nonsense' | put docs/cadence.toml; save x; g update-ref refs/remotes/origin/main HEAD; conf "$D" "$B"; g rm -q --cached src/a.py; mv "$R/src/a.py" "$TMP/"; put src/z.py <<< 'X = 1'
fails "4d a merge-base whose settings cannot be read is not taken for one with none" "the merge-base's [lint] cannot be read"

recorded; conf '[lint.drop]' '"BLE001 @ src/**" = "a test"'; save x -m "Lint-change: a test"; run; says "lint-change +0 -1 fn 0" && ok "4e a marker no longer in force is not counted" || bad "4e"
recorded; put ruff.toml <<< 'line-length = '; save x; g update-ref refs/remotes/origin/main HEAD; own | put ruff.toml
fails "4f a merge-base whose ruff config is broken counts as empty" "the merge-base cannot be read as this set reads it" "BLE001: 1 recorded here, and 0"
save x -m "Lint-change: a config that could not be read"; passes "4g and its cure passes with the trailer"
recorded; printf '[project]\nname = "x"\nversion = "1"\nrequires-python = ">=3.12"\n' | put pyproject.toml; save x; g update-ref refs/remotes/origin/main HEAD
swap pyproject.toml '3.12' '3.8'; weaker "an older requires-python" 'ruff checks for Python 3.8 here and 3.12 at the merge-base, and some rules ask less of an older one: `requires-python` goes from ">=3.12" to ">=3.8"'
sed -i /requires/d "$R/pyproject.toml"; weaker "no requires-python any more" '`requires-python` goes from ">=3.12" to none (ruff takes its default where that names no version it knows)'
swap pyproject.toml '3.12' '3.13'; passes "4h a newer one needs no trailer"
for b in '>3.12' '> 3.12.1' '~=3.12' '===3.12' '>=3, >3.12' '<4, >3.12'; do back; swap pyproject.toml '>=3.12' "$b"; passes "4i nor does $b, another way to write it (TD-383)"; done
for b in '>3.11 to 3.11' '>=3.12, >3.8 to 3.8' '>2.7 to 3.10' '<3.13 to 3.10' '!=3.12.1 to 3.10' '>=3 to 3.10'; do
  back; swap pyproject.toml '>=3.12' "${b% to *}"; weaker "${b% to *}" "ruff checks for Python ${b##* } here and 3.12 at the merge-base"
done

# 4j. with a root ruff config, a version ruff does not know gives way to its default, 3.10, in silence (TD-400)
python() { printf '[project]\nname = "x"\nversion = "1"\n%s\n' "${1:+requires-python = \"$1\"}" | put pyproject.toml; }   # python [SPEC]
from() { python "$1"; g add -A; g commit -q --allow-empty -m "main has $1"; g update-ref refs/remotes/origin/main HEAD; }                   # from [SPEC]: main has it
from '>=3.6'; python '>=3.8'; weaker "a version ruff does not know, moved to an older one than its default" 'ruff checks for Python 3.8 here and 3.10 at the merge-base'
python '>=3.8'; own 'line-length = 200' | put ruff.toml; fails "4j1 it is said beside another change of the ruff config" "the root ruff config is not the merge-base's" 'ruff checks for Python 3.8 here and 3.10 at the merge-base'
says "takes its default" && bad "4j2" || ok "4j2 and no default is named where ruff knows the version"; back
python '>=3.11'; passes "4k moved to a newer one than its default, it needs no trailer"
from ''; python '>=3.8'; weaker "nor may one older than the default come where there was none" 'goes from none to ">=3.8"'
from '>=3.8'; python '>=3.9'; passes "4m from >=3.8 to >=3.9 needs none"
python '>=3.6'; passes "4n nor from >=3.8 to >=3.6, which ruff checks for as 3.10"
from '>=3.14'; python '>=3.99'; weaker "one newer than ruff knows is held to the default" 'goes from ">=3.14" to ">=3.99" (ruff takes its default where that names no version it knows)'
own 'target-version = "py312"' 'force-exclude = true' 'exclude = ["ruff.toml"]' | put ruff.toml; from '>=3.12'; python '>=3.8'; passes "4p where the ruff config names the version, requires-python moves nothing"
own 'target-version = "py39"' 'force-exclude = true' 'exclude = ["ruff.toml"]' | put ruff.toml; python '>=3.9'
fails "4p1 a target-version that moves is the config's line, and requires-python is not blamed" "the root ruff config is not"; says "ruff checks for" && bad "4p2" || ok "4p2 and that is all it says"
back; own 'extend = "base/pyproject.toml"' | put ruff.toml; printf '[project]\nrequires-python = ">=3.12"\n[tool.ruff]\n' | put base/pyproject.toml; conf 'skip = ["base/**"]'; from ''
swap base/pyproject.toml '3.12' '3.8'; weaker "an older one in a pyproject.toml the config extends" 'ruff checks for Python 3.8 here and 3.12 at the merge-base, and some rules ask less of an older one: what the root ruff config takes by its `extend` moved'

# 4q. with no root ruff config lint.py passes the version itself, and ruff refuses one it does not know
recorded 'tiers = "bug"'; rm "$R/ruff.toml"; from '>=3.12'; python '>=3.8'; weaker "an older one with no ruff config" 'ruff checks for Python 3.8 here and 3.12'
python '>=3.99'; run; [ "$rc" = 2 ] && says "\`requires-python\` is \">=3.99\", and ruff $VER does not know Python 3.99: take a ruff that does" && ok "4r one newer than ruff knows stops the run by name" || bad "4r"
own | put ruff.toml; save x -m "Lint-change: a test"
fake '[[ " $* " = *" --show-settings "* ]] && { '"$(command -v ruff)"' "$@" | grep -v ^analyze.target; exit 0; }'; out=$(PATH="$TMP/bin:$PATH" python3 "$LINT" --repo "$R" 2>&1); rc=$?
[ "$rc" = 2 ] && says "no longer names its Python version" && ok "4r1 a ruff that no longer says its version stops the run, whatever the trailer" || bad "4r1"
g rm -q --cached ruff.toml; rm "$R/ruff.toml"
from '>=3.6'; own | put ruff.toml; passes "4s a ruff config added, and 3.6 is then read as 3.10, not 3.7"; save x; g update-ref refs/remotes/origin/main HEAD
rm "$R/ruff.toml"; weaker "one taken away, and it is read as 3.7 again" 'ruff checks for Python 3.7 here and 3.10 at the merge-base, and some rules ask less of an older one: the root ruff config is gone, and `requires-python` is ">=3.6"'
rm "$R/ruff.toml"; python '>=3.8'; weaker "one taken away as requires-python rises" 'the root ruff config is gone, and `requires-python` goes from ">=3.6" to ">=3.8"'
rm "$R/ruff.toml"; from '>=3.14'; own | put ruff.toml; python '>=3.99'; weaker "one added beside a version ruff does not know" 'the root ruff config is new, and `requires-python` goes from ">=3.14" to ">=3.99"'

# 5. a comment that excuses more than its line
recorded; for c in '# ruff: noqa' '# flake8: noqa' '# ruff: noqa: F401' '# ruff: file-ignore[F401]' '# ruff: disable[F401]' '# ruff: ignore[F401]'; do
  printf '%s\nimport os\n' "$c" | put src/b.py; [ "$c" = '# ruff: disable[F401]' ] && echo '# ruff: enable[F401]' >> "$R/src/b.py"
  fails "5 an added $c fails" "src/b.py:1: \`# " "Excuse a fault on its own line"
done
for c in '# a word  # ruff: ignore[F401] why' '# a word# ruff: ignore[T201, F401] why' '# noqa: F811 why  # ruff: ignore[F401] why'; do   # ruff obeys each (TD-399)
  put src/b.py <<< "import os  $c"; fails "5 an added $c fails" "src/b.py:1: \`# ruff: ignore\`" "Excuse a fault on its own line"
done
for c in file-ignore disable; do
  printf 'import os  # noqa: F401 why  # ruff: %s[F401]\n' "$c" | put src/b.py; passes "5 a $c after another comment, which ruff does not obey, is none"
done
for c in 'ruff: noqa' 'flake8: noqa' 'ruff: noqa: F401' 'flake8: noqa: F401'; do   # ruff obeys each only on a line with no code (TD-443)
  for t in "import os  # $c" "import os  # a word  # $c"; do
    put src/b.py <<< "$t"; fails "5 ruff reports the fault beside an added $t" "F401"
    says "one more than the merge-base has" && bad "5 and it is counted as an excuse" || ok "5 and it is not counted as an excuse"
  done
  printf '# a word  # %s\nimport os\n' "$c" | put src/b.py; fails "5 an added $c after another comment on a line with no code fails" "src/b.py:1: \`# ${c%: F401}\`" "one more than the merge-base has"
  printf 'if 1:\n    # %s\n    import os\n' "$c" | put src/b.py; fails "5 so does an indented one" "src/b.py:2: \`# ${c%: F401}\`" "one more than the merge-base has"
done
idle() {   # idle NAME TEXT: ruff does not obey the excuse in this file, and it is not counted (TD-462)
  printf "$2" | put src/b.py; fails "5e ruff reports the fault beside $1" "F401"
  says "one more than the merge-base has" && bad "5e and $1 is counted as an excuse" || ok "5e and $1 is not counted as an excuse"
}
holds() {   # holds NAME FORM TEXT: ruff obeys it, so the fault is not reported and the excuse is counted
  printf "$3" | put src/b.py; fails "5f $1 is counted" "\`# ruff: $2\` of F401, one more than the merge-base has"
  says "imported but unused" && bad "5f ruff obeys $1" || ok "5f ruff obeys $1"
}
E='# ruff: enable[F401]'
idle "a file-ignore that trails code" 'import os  # ruff: file-ignore[F401]\n'
idle "an indented file-ignore" 'if 1:\n    # ruff: file-ignore[F401]\n    import os\n'
idle "a disable that trails code" "import os  # ruff: disable[F401]\n$E\n"
idle "a disable that trails the line before" "X = 1  # ruff: disable[F401]\nimport os\n$E\n"
idle "an ignore after another comment on a line with no code" '# a word  # ruff: ignore[F401]\nimport os\n'
idle "an indented one" 'if 1:\n    # a word  # ruff: ignore[F401]\n    import os\n'
holds "an ignore after one whose list ruff cannot read" ignore 'import os  # ruff: ignore[F401.]  # ruff: ignore[F401]\n'
holds "a file-ignore below the code" file-ignore 'import os\n# ruff: file-ignore[F401]\n'
holds "one inside brackets, in the first column" file-ignore 'from os import (\n# ruff: file-ignore[F401]\n    path,\n)\n'
holds "an indented disable" disable "if 1:\n    # ruff: disable[F401]\n    import os\n    $E\n"
holds "a disable inside brackets, in the first column" disable "from os import (\n# ruff: disable[F401]\n    path,\n$E\n)\n"
holds "a disable inside brackets, at its block's indentation" disable "if 1:\n    from os import (\n    # ruff: disable[F401]\n        path,\n    )\n$E\n"
holds "a code joined to another" noqa '# ruff: noqa: F811, F811F401\nimport os\n'
holds "an ignore that trails code" ignore 'import os  # ruff: ignore[F401]\n'
holds "an indented ignore" ignore 'if 1:\n    # ruff: ignore[F401]\n    import os\n'
holds "an ignore inside brackets" ignore 'from os import (\n    # ruff: ignore[F401]\n    path,\n)\n'

# 5g. a comment that only quotes one: its cure is a quote's where ruff obeys it, and it passes where ruff does not (TD-463)
for c in '`# ruff: noqa: F401 `' '`# ruff: noqa `' '"# flake8: noqa: F401 why"' '`# ruff: noqa:,F401, F811 ` here' '`# flake8: noqa#`'; do
  printf '# as in %s\nimport os\n' "$c" | put src/b.py; fails "5g one that quotes $c, which ruff obeys, fails with the cure that fits" "src/b.py:1: \`# as in $c\` quotes an excuse" "quote it without its \`#\`"
  says "one more than the merge-base has" || says "imported but unused" && bad "5g1 $c" || ok "5g1 and not as an excuse that is meant, nor is the fault it hides reported"
done
printf '# as in `# ruff: noqa: F401, F811 `\nimport os\n' | put src/b.py; run; [ "$(grep -c "quotes an excuse" <<< "$out")" = 1 ] && ok "5g2 and one that names two codes is said once" || bad "5g2"
save x -m "Lint-change: a try"; fails "5g3 and no trailer lets it through" "quotes an excuse"; g reset -q --hard origin/main
put src/b.py <<< 'import os  # as in `# ruff: ignore[F401]`'; fails "5g4 so does a quoted ignore of a block" "src/b.py:1:" "quotes an excuse"
for c in '`# ruff: noqa: F401`' '`# ruff: noqa`' '"# flake8: noqa: F401"' '`# ruff: noqa: F401, F811`' '`# ruff: noqa: <code>`' '`ruff: noqa: F401 `'; do
  printf '# as in %s\nX = 1\n' "$c" | put src/b.py; passes "5h one that quotes $c, which ruff does not obey, passes"
  printf '# as in %s\nimport os\n' "$c" | put src/b.py; fails "5h1 and the fault below it is reported" "imported but unused"; says "quotes an excuse" && bad "5h2 $c" || ok "5h2 with no word of a quote"
done
printf '# as in `# ruff: noqa: F401 `\nimport os\n' | put src/b.py; save x; g update-ref refs/remotes/origin/main HEAD
g mv src/b.py src/q.py; passes "5i a quote that was there may move"; save x; g update-ref refs/remotes/origin/main HEAD
printf '# as in `# ruff: noqa: F401 `\n%.0s' 1 2 | put src/q.py; echo 'import os' >> "$R/src/q.py"; fails "5i0 a second one of the same words in its file is asked" "src/q.py:2: \`# as in" "quotes an excuse"; says "src/q.py:1:" && bad "5i0a" || ok "5i0a with the old one not named"; back
printf '# as in `# ruff: noqa: T201 `\nprint(1)\n' | put src/t.py; passes "5i0b one of a code that is not on is the repo's own"; rm "$R/src/t.py"
printf '# as in `# ruff: noqa: F401 `\nimport os\n' | put src/r.py; fails "5i1 and one more of it is asked, alone" "src/r.py:1:" "quotes an excuse"; says "src/q.py:1" && bad "5i2" || ok "5i2 with the old one not named"
printf '# ruff: noqa: F401\nimport os\n' | put src/r.py; fails "5i3 one that is meant beside an old quote is still one over a file" "one more than the merge-base has" "Excuse a fault on its own line"
Q='# as in `# ruff: noqa: F401 `'
rm "$R/src/r.py"; printf '%s\nimport os\n' "$Q" | put src/b.py; fails "5i4 a new one is named, not the same words in a later file that was there" "src/b.py:1: \`$Q\` quotes an excuse"; says "src/q.py:1" && bad "5i5" || ok "5i5 with the old one not named"
printf '# ruff: noqa: F401\nimport os\n' | put src/q.py; save x -m "Lint-change: a try"
fails "5i6 one added as an old one is made a real excuse is asked too, whatever the trailer" "src/b.py:1: \`$Q\` quotes an excuse"
g rm -q -f src/b.py; save x; g update-ref refs/remotes/origin/main HEAD; printf '%s\nimport os\n' "$Q" | put src/q.py; fails "5i7 so is an excuse that is meant, put in quotes" "src/q.py:1: \`$Q\` quotes an excuse"
back; g rm -q src/q.py; printf '%s\nimport os\n' "$Q" | put src/b.py; fails "5i8 and one added as a real one goes from another file" "src/b.py:1: \`$Q\` quotes an excuse"
g reset -q --hard; printf '%s\nimport os\n' "$Q" | put src/q.py; cp "$R/ruff.toml" "$TMP/ruff.toml"; put ruff.toml <<< 'line-length = '; save x; g update-ref refs/remotes/origin/main HEAD
cp "$TMP/ruff.toml" "$R/ruff.toml"; save x -m "Lint-change: a config that could not be read"; passes "5i9 with a merge-base ruff cannot read, a quote in a file left alone is not asked"
python3 - "$DC/files/scripts" <<'P' && ok "5j each form of a noqa over a file that ruff obeys is read, with its codes, and none that it does not" || bad "5j"
import sys
sys.path.insert(0, sys.argv[1])
import lint
F, B = {"F401"}, {"F401", "E711"}   # as tried on ruff 0.16.3 (TD-463); {""}: every rule
reads = {"": {""}, " why": {""}, "#": {""}, " `": {""}, ": F401": F, ":F401 why": F, ":,F401": F, ": F401, why": F, ": F401#": F, " : F401": F, ": F401, E711": B, ": F401 E711 `": B, ": F401E711": B, ": F401, F401E711": B, ":, F401E711, E711": B,
         "`": None, ",": None, ".": None, ":": None, " :": None, ": why": None, ": F401`": None, ": F401.": None, ": F401, E711`": None, ": F401 E711x": None, ": F401, E711, E711`": None,
         "\x1c": None, ":\x1fF401": None, ": F401\x1c": None}   # which Python takes for space, and ruff does not (TD-483)
def read(tail):
    m = lint.WIDE_RE.search(f"# `# ruff: noqa{tail}")
    return m and (set(lint.CODES_RE.findall(m["codes"] or "")) or {""})
wrong = [t for t, want in reads.items() if read(t) != want]
def wide(comment):
    tool = lint.Ruff("/", {"rule": {}}, {"drops": [], "tiers": []})
    tool.excuses, tool.wide, tool.wide_at, tool.wide_quotes, tool.said = {}, lint.Counter(), {}, [], {}
    tool.scan_comment("a.py", 1, "", comment)
    return {code for _, code in tool.wide}
# the first `noqa` over a file decides, even one ruff cannot read, and none of these spaces is one to ruff (tried on 0.16.3, TD-483)
whole = {"# ruff: noqa- # ruff: noqa": set(), "# ruff: noqa: F401. # ruff: noqa: F401": set(), "# flake8: noqa- # ruff: noqa": set(), "# ruff: noqa: F811 # ruff: noqa: F401": {"F811"},
         "# noqa- # ruff: noqa": {""}, "# ruff: x # ruff: noqa": {""}, "# ruff: noqa # ruff: noqa-": {""}, "#\x1cruff: noqa # ruff: noqa": {""},
         "#\x1cruff: noqa": set(), "# ruff\x1c: noqa": set(), "# ruff:\x1cnoqa: F401": set(), "# ruff: file-ignore\x1c[F401]": set(), "# ruff:\x1fignore[F401]": set(), "# ruff: ignore[F401\x1c]": set(), 
         "#\x1cruff: file-ignore[F401]": set(), "# ruff\x1c: disable[F401]": set(), "# ruff:\x1cfile-ignore[F401]": set(), "#\x1cruff: ignore[F401]": set(), "# ruff\x1c: ignore[F401]": set(),
         "# ruff\x1c: noqa # ruff: noqa": {""}, "# ruff:\x1cnoqa # ruff: noqa": {""}, "# ruff: ignore[F401]": F}
wrong += [c for c, want in whole.items() if wide(c) != want]
sys.exit(f"read wrongly: {wrong}" if wrong else 0)
P
# 5k. an excuse in brackets counts where ruff can read its whole list, for the items that are codes: each form and list by both (TD-497)
out=$(python3 - "$DC/files/scripts" "$TMP/lists" <<'P'
import json, os, subprocess, sys
sys.path.insert(0, sys.argv[1])
import lint
root = sys.argv[2]
os.mkdir(root)
F, B, E = {"F401"}, {"F401", "E711"}, {"E711"}
lists = {"F401": F, "F401,": F, "F401 ,": F, " F401\t,\x0b": F, "F401\xa0,\u2003E711": B, "F401,E711,": B, "F401, e711": F, "F401, \xe9": F, "F401, \u0915\u0940": F, "F401, \u24d0": F, "F401, a:b-c_9": F, "F401, no-such-rule": F, "F401, F401:": F, "F401:, E711": E, "F401-, E711": E}
lists |= dict.fromkeys(["F401.", "F401:", "F401-", "F401_", "F401\xe9", "F401E711", "F401 E711", "F401, E711.", "F401,,E711", "F401,,", ",F401", "", ",", "F401;E711", "F401/E711", "F401 why", "F401 # why", "F401, 'E711'", "F401, (E711)",
                        "F401, E*", "F401, 9", "F401, _a", "F401, -a", "F401, :a", "[F401", "F401\u200b"], set())
cases = []
for said, want in lists.items():
    for form, text in {"ignore": "import os  # ruff: ignore[{0}]\nY = X == None  # ruff: ignore[{0}]\n", "file-ignore": "# ruff: file-ignore[{0}]\nimport os\nY = X == None\n",
                       "disable": "# ruff: disable[{0}]\nimport os\nY = X == None\n# ruff: enable[{0}]\n"}.items():
        name = f"f{len(cases)}.py"
        with open(os.path.join(root, name), "w", encoding="utf-8") as f:
            f.write(text.format(said))
        cases.append((name, form, said, want))
p = subprocess.run(["ruff", "check", "--isolated", "--no-cache", "--select", "F401,E711", "--output-format", "json", root], capture_output=True, text=True)
left = {(os.path.basename(d["filename"]), d["code"]) for d in json.loads(p.stdout)}
tool = lint.Ruff(root, {"rule": {}}, {"drops": [], "tiers": []})
wrong = []
for name, form, said, want in cases:
    unread, ruff = tool.scan([name]), {c for c in B if (name, c) not in left}
    read = {c for _, c in tool.wide}
    if unread or not ruff == read == want:
        wrong.append(f"{form}[{said!a}]: ruff obeys {sorted(ruff)}, lint.py reads {sorted(read)}, the test wants {sorted(want)}")
subprocess.run([sys.executable, "-c", "import lint; lint.WIDE_RE.search('# ruff: ignore[' + '\\xe9' * 5000 + '.]')"], cwd=sys.argv[1], timeout=60, check=True)   # a long item ruff cannot read ends
print("\n".join(wrong) or "OK")
P
); rc=$?; [ "$out" = OK ] && ok "5k each list in brackets is read as ruff reads it, in each form" || bad "5k"
g reset -q --hard "$(g rev-list --max-parents=0 HEAD)"; g update-ref refs/remotes/origin/main HEAD
printf '# ruff: noqa: F401\nimport os\n' | put src/b.py
save x -m "Lint-change: a made file"; passes "5b with the trailer it passes"; g update-ref refs/remotes/origin/main HEAD
g mv src/b.py src/c.py; passes "5c one that was there may move"
printf '# ruff: noqa: T201\nprint(1)\n' | put src/d.py; passes "5d one of a code that is not on is the repo's own"

# 5n. with preview on, ruff obeys a rule's name in brackets as it does its code, and it is counted as that code (TD-505)
recorded; own 'preview = true' | put ruff.toml; save x; g update-ref refs/remotes/origin/main HEAD
U='unused-import'
holds "a file-ignore by name, with preview on," file-ignore "# ruff: file-ignore[$U]\nimport os\n"
holds "a disable by name" disable "# ruff: disable[$U]\nimport os\n# ruff: enable[$U]\n"
holds "an ignore by name" ignore "import os  # ruff: ignore[$U]\n"
holds "a name beside one that is no rule's" ignore "import os  # ruff: ignore[no-such-rule, $U] why\n"
idle "a name in capitals" '# ruff: file-ignore[Unused-Import]\nimport os\n'
idle "a name in a noqa over the file" "# ruff: noqa: $U\nimport os\n"
printf '# as in `# ruff: file-ignore[%s]`\nX = 1\n' "$U" | put src/b.py; passes "5n a file-ignore that a comment quotes does not open it, and is none"
put src/b.py <<< "import os  # as in \`# ruff: ignore[$U]\`"; fails "5n1 a quoted ignore by name is asked as a quote" "src/b.py:1:" "quotes an excuse"
printf '# ruff: file-ignore[print]\nprint(1)\n' | put src/b.py; passes "5n2 the name of a rule that is not on is the repo's own"
printf '# ruff: file-ignore[%s]\nimport os\n' "$U" | put src/b.py; save x -m "Lint-change: a test"; passes "5n3 with the trailer it passes"; g update-ref refs/remotes/origin/main HEAD
passes "5n4 one that was there is not asked"
printf '# ruff: file-ignore[F401]\nimport os\n' | put src/b.py; passes "5n5 nor is it when it takes the code in place of the name"
back; own | put ruff.toml; fails "5n6 with preview turned off the name excuses nothing" "imported but unused"
back; own 'preview = true' 'lint.preview = false' | put ruff.toml; fails "5n7 nor with it off for the linter alone" "imported but unused"
recorded
idle "a file-ignore by name, with preview off," "# ruff: file-ignore[$U]\nimport os\n"
idle "a disable by name, with preview off," "# ruff: disable[$U]\nimport os\n# ruff: enable[$U]\n"
idle "an ignore by name, with preview off," "import os  # ruff: ignore[$U]\n"
rm "$R/src/b.py"; printf '# ruff: file-ignore[%s]\nX = 1\n' "$U" | put src/n.py; save x; g update-ref refs/remotes/origin/main HEAD; own 'preview = true' | put ruff.toml; printf 'import os\n' >> "$R/src/n.py"
fails "5n8 one that preview, turned on here, brings to life is asked" "\`# ruff: file-ignore\` of F401, one more than the merge-base has"
fake '[[ " $* " = *" rule --all "* ]] && { echo "{}"; echo "[1]"; exit 0; }'; out=$(PATH="$TMP/bin:$PATH" python3 "$LINT" --repo "$R" 2>&1); rc=$?
[ "$rc" = 2 ] && says "no longer lists its rules as this script reads them" && ok "5n9 a ruff whose list of names cannot be read stops the run" || bad "5n9"
fake '[[ " $* " = *" --show-settings "* ]] && { '"$(command -v ruff)"' "$@" | grep -v ^linter.preview; exit 0; }'; out=$(PATH="$TMP/bin:$PATH" python3 "$LINT" --repo "$R" 2>&1); rc=$?
[ "$rc" = 2 ] && says "no longer says whether \`preview\` is on" && ok "5n10 so does one that no longer says whether preview is on" || bad "5n10"

# 6. an excuse gives its reason
recorded 'tiers = "bug, dead, types"'; printf 'import os  # noqa: F401\nX = 1  # noqa: T201\n' | put src/old.py; save x; g update-ref refs/remotes/origin/main HEAD
passes "6 an excuse with no reason that was there is not asked"
printf '"""Doc."""\n\nimport os  # noqa: F401\n\nif 1:\n    X = 1  # noqa: T201\n' | put src/old.py; passes "6b nor when its line moves"
back; printf 'import os.path  # noqa: F401\nX = 1  # noqa: T201\n' | put src/old.py; fails "6c it is when its line changes" "src/old.py:1: \`# noqa: F401\` gives no reason (F401)" "say why after its codes"
back; put src/n.py <<< 'import os  # noqa: F401'; fails "6d a new excuse with no reason fails" "src/n.py:1:"
put src/n.py <<< 'import os  # noqa: F401 a plugin reads it'; passes "6e one with a reason passes"
put src/n.py <<< 'import os  # noqa: F401 — '; fails "6f a dash is no reason" "src/n.py:1:"
put src/n.py <<< 'import os  # noqa'; fails "6g one that names no rule fails" "it names no rule" "PGH004"; rm "$R/src/n.py"
printf 'import sys  # noqa: T201\n' | put src/old.py; save x; g update-ref refs/remotes/origin/main HEAD; run --baseline; save x -m "Lint-change: a test"
passes "6h a line --baseline wrote on is not asked for the reason it never had"

# 6i. a comment that only quotes an excuse: left alone where ruff cannot read it, else its cure is a quote's (TD-402)
recorded 'tiers = "bug, dead, types"'
for c in '`# noqa: F401` here' '"# noqa: F401"' '`# noqa: F401, E711`' '"# noqa: F401 E711".' '`# noqa` and then `# noqa F401`' '`noqa F401` here'; do
  put src/n.py <<< "X = 1  # as in $c"; passes "6i a comment that quotes $c, which excuses nothing, passes"
done
for c in '`# noqa: F401`' '`# noqa: F401, E711`'; do   # one code ruff cannot read voids them all (TD-474)
  put src/n.py <<< "import os  # as in $c here"; fails "6i1 and the fault beside $c is reported" "imported but unused"
  says "names no rule" || says "quotes an excuse" && bad "6i2 $c" || ok "6i2 with no word of a reason"
done
for c in '`# noqa F401` here' '"# noqa: F401 "' '`# noqa: F401, E711 `' '`# noqa:,F401 `' '`# noqa#`'; do   # ruff takes a comma ahead of the codes, and a `#` right after
  put src/n.py <<< "import os  # as in $c"; fails "6j one that quotes $c, which ruff obeys, fails with the cure that fits" "src/n.py:1: \`# as in $c\` quotes an excuse" "quote it without its \`#\`"
  says "say why after its codes" && bad "6j1 $c" || ok "6j1 and not with the cure of an excuse that is meant"
done
put src/n.py <<< 'import os  # noqa: why'; fails "6k one ruff cannot read that is no quote is still asked for its rule" "it names no rule" "say why after its codes"
put src/n.py <<< 'X = 1  # noqa: F401, E711. A plugin reads it'; fails "6k1 nor is one of two codes, the last of them unreadable, taken for one of the first (TD-474)" "src/n.py:1:" "it names no rule"
for c in '# noqa- see # noqa: F401' '# noqax # noqa' '# noqa, F401 # noqa: F401 why'; do   # the first decides, and ruff cannot read it (TD-483)
  put src/n.py <<< "X = 1  $c"; passes "6k3 $c excuses nothing, and is asked for no reason"
  put src/n.py <<< "import os  $c"; fails "6k4 and the fault beside it is reported" "imported but unused" "failed: 1 to cure"
done
put src/n.py <<< 'import os; import os  # noqa: F401F811 a plugin reads it'; run; says "names no rule" && bad "6k2" || ok "6k2 one of two codes joined to one another names them"
put src/n.py <<< 'X = 1  # as in `# noqa: F401` here'; save x; g update-ref refs/remotes/origin/main HEAD
put src/n.py <<< 'X = 1  # noqa'; fails "6l a quote that excused nothing at the merge-base spares no excuse on its line" "src/n.py:1: \`# noqa\` gives no reason (it names no rule)"
for c in 'F401, E711.' 'F401.'; do
  put src/n.py <<< "import os  # noqa: $c"; save x; g update-ref refs/remotes/origin/main HEAD
  for x in '# noqa: F401' '# noqa'; do put src/n.py <<< "import os  $x"; fails "6l1 nor does one ruff could not read there ($c) spare $x" "src/n.py:1: \`$x\` gives no reason"; done
  printf '"""Doc."""\n\nimport os  # noqa: %s\n' "$c" | put src/n.py; run; says "names no rule" && bad "6l2 $c" || ok "6l2 while the same one, moved, is not asked for its rule"
done
put src/n.py <<< 'X = 1  # as in `# noqa F401` here'; save x; g update-ref refs/remotes/origin/main HEAD
printf '"""Doc."""\n\nX = 1  # as in `# noqa F401` here\n' | put src/n.py; run; says "PGH004" && says "lint.py: failed: 2 to cure" && ok "6m one ruff obeys that was there is not asked: ruff's own PGH004 and RUF100 are all there is" || bad "6m"

# an `enable` ends a wide excuse, and so is none itself (TD-391)
recorded; printf '# ruff: disable[F401]\nimport os\n' | put src/b.py; save b; g update-ref refs/remotes/origin/main HEAD
echo '# ruff: enable[F401]' >> "$R/src/b.py"; passes "an added enable lets nothing more pass"

finish
