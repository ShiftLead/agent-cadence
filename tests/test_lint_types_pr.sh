#!/usr/bin/env bash
# What a pull request may not do to the type checker's record, its config and its excuses (TD-333; see test_lint_types.sh). Offline.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"
. "$DC/tests/fixtures/lint_types.sh"

# 1. the first record needs the trailer, and so does one that grows
repo 'exempt = []'; python; two; sed -i 's/"on"/"off"/' "$R/docs/cadence.toml"; main; sed -i 's/"off"/"on"/' "$R/docs/cadence.toml"; run --baseline; save on
fails "1 a first record with no trailer" "reportOptionalMemberAccess: 1 recorded here, and 0 at the merge-base; among src/a.py" "reportReturnType: 1 recorded"
g commit -q --amend -m "on" -m "Lint-change: the type checker is turned on"; passes "1a with it, it passes"; says "lint-change +2 -0 fn 0" && ok "1b and the mark counts the errors" || bad "1b"
typed; printf '\n\ndef h(x: int) -> str:\n    return x\n' >> "$R/src/a.py"; run --baseline
fails "1c one more of a rule, recorded" "reportReturnType: 2 recorded here, and 1 at the merge-base"

# 2. the config
typed; cfg ', "reportCallIssue": false'; fails "2 a rule turned off in the config needs the trailer" "pyrightconfig.json: the type checker's config is not the merge-base's" "Say why this pull request lets more pass"
save x -m "Lint-change: a try"; passes "2a and passes with it"
typed; cfg ', "extraPaths": ["lib"]'; fails "2b so does any other change of it" "is not the merge-base's"
typed; { echo '[project]'; echo 'name = "x"'; echo 'requires-python = ">=3.9"'; echo '[tool.basedpyright]'; tr -d '"' <<< "$G" | sed 's/, /\n/g; s/: \([a-z]*\)/ = "\1"/g'; } | put pyproject.toml; rm "$R/pyrightconfig.json"
passes "2c the same settings in another file are no change"
lower() { sed -i 's/>=3.9/>=3.8/' "$R/pyproject.toml"; }
for v in '' ', "pythonVersion": "3.9"'; do   # no .py file, so the checker is given nothing to read: only the settings are compared
  repo; python; printf 'target-version = "py39"\nlint.ignore = ["RUF100"]\nextend-include = ["*.script"]\n[extension]\nscript = "python"\n' | put ruff.toml
  cfg "$v"; put src/a.script <<< 'X = 1'; put docs/lint-baseline.json <<< "{\"tools\": {\"ruff\": \"$VER\"}}"; main; lower
  if [ -n "$v" ]; then passes "2e and moves nothing where the checker's config names its version"
  else fails "2d an older requires-python is the checker's version too, whatever ruff's config names (TD-400)" 'the type checker checks for Python 3.8 here and 3.9 at the merge-base: `requires-python` goes from ">=3.9" to ">=3.8"' "Say why this pull request lets more pass"; fi
  [ -n "$v" ] || { cfg ', "extraPaths": ["lib"]'; fails "2d1 and it is said beside another change of the checker's config" "the type checker's config is not the merge-base's" 'checks for Python 3.8 here and 3.9'; }
done
cfg ''; fails "2f a pythonVersion taken out is the config's line, and requires-python is not blamed" "the type checker's config is not the merge-base's"; says "checks for Python" && bad "2g" || ok "2g and that is all it says"
cfg ''; sed -i 's/"on"/"off"/' "$R/docs/cadence.toml"; sed -i 's/>=3.8/>=3.9/' "$R/pyproject.toml"; save x; g update-ref refs/remotes/origin/main HEAD; sed -i 's/"off"/"on"/' "$R/docs/cadence.toml"; lower
passes "2h nor is anything lowered where the merge-base had the type checker off"

# 3. excuses over a whole file, and on a line
typed; for c in '# type: ignore' '#!/usr/bin/env python3
# a header
# type: ignore[x] why' '# pyright: basic' '# pyright: reportReturnType=false'; do
  printf '%s\nX: int = 1\n' "$c" | put src/w.py; fails "3 over a file: $(tail -1 <<< "$c")" "src/w.py: \`# " "over the whole file, one more than the merge-base has" "Excuse a fault on its own line"
done
save x -m "Lint-change: made by a tool"; passes "3a which the trailer lets through"
typed; put src/w.py <<'P'
import typing
from typing import no_type_check as quiet


@quiet
def f() -> int:
    return "a"


@typing.no_type_check
def g() -> int:
    return "a"
P
fails "3g no_type_check over a function, by whatever name, needs the trailer too" "src/w.py: \`@no_type_check\` over the whole function, one more than the merge-base has"
save x -m "Lint-change: made by a tool"; passes "3h which lets it through"
g update-ref refs/remotes/origin/main HEAD; echo '# more' >> "$R/src/w.py"; passes "3i one that was there is not asked"
python3 - "$DC/files/scripts" <<'P' && ok "3j in a file whose syntax this Python cannot read, every excuse is still seen" || bad "3j"
import sys
sys.path.insert(0, sys.argv[1])
import lint
newer = "from typing import (no_type_check as q,\n    cast)\nX = 1  # type: ignore[x] why\n@q\ndef f(): pass\nif 1: import re; q(f)\nmatch 1 2:\n    pass\n"
lines, whole, _ = lint.Basedpyright.excuses_of(newer.encode())
torn = lint.Basedpyright.excuses_of(b"no_type_check = (")   # no Python at all: a run names that by itself
uses = {"if 1: from typing import no_type_check as q\n@q\ndef f(): pass\n@q\ndef g(): pass\n": 2, "from typing import no_type_check as q\nx.q(q=1)\n": 0,
        "import typing\ny = typing.no_type_check\nz = typing.no_type_check\n": 2, "if 1: from typing import no_type_check\n": 0}
if [lint.unchecked_uses(text) for text in uses] != list(uses.values()):
    sys.exit(1)
sys.exit(not (len(lines) == 1 and whole["@no_type_check", ""] == 2 and not torn[0] and not torn[1]))
P
typed; printf '# pyright: strict, reportReturnType=true, reportCallIssue=error\nX: int = 1\n' | put src/w.py; passes "3b one that only asks for more is none"
typed; printf 'Y = 1\nX: int = "a"  # type: ignore\nZ: int = "a"  # type: ignore[assignment] why\n' | put src/w.py; save x -m "Lint-change: a try"
fails "3c # type: ignore on a line fails in every form, whatever the trailer" 'src/w.py:2: `# type: ignore`' 'src/w.py:3: `# type: ignore[assignment] why`' "Excuse a type error by its rule"
typed; printf 'X: int = "a"  # pyright: ignore[reportAssignmentType]\nY: int = "a"  # noqa: F401 z  # pyright: ignore[reportAssignmentType]\n' | put src/w.py
run; says 'src/w.py:1: `# pyright: ignore[reportAssignmentType]` gives no reason (reportAssignmentType)' && says "src/w.py:2:" && ok "3d a rule excused with no reason fails" || bad "3d"
put src/w.py <<< 'X: int = "a"  # pyright: ignore[reportAssignmentType] a trial'; passes "3e and with one it passes"
put src/w.py <<< 'X: int = 1  # pyright: ignore[reportAssignmentType] a trial'; fails "3f one that excuses nothing fails" "reportUnnecessaryTypeIgnoreComment — Take away"

# 3k. a comment that only quotes an excuse: its cure is a quote's where the checker obeys it, and it passes where it does not (TD-444)
typed; I='# pyright: ignore[reportAssignmentType]'
for c in "\`$I\`" "\"$I\"" '`# type: ignore[assignment]` here' '`# type: ignore [ty:some-rule_1]`'; do
  put src/w.py <<< "X: int = \"a\"  # as in $c"; fails "3k one that quotes $c, which the checker obeys, fails with the cure that fits" "src/w.py:1: \`# as in $c\` quotes an excuse" "quote it without its \`#\`"
  says "say why after its codes" || says "Excuse a type error by its rule" && bad "3k1 $c" || ok "3k1 and not with the cure of an excuse that is meant"
done
for c in '`pyright: ignore[reportAssignmentType]`' '`# pyright: ignore[<rule>]`' '`# type: ignore[<rule>]`' '`# type: ignore`'; do
  put src/w.py <<< "X = 1  # as in $c"; passes "3l one that quotes $c, which the checker does not obey, passes"
  put src/w.py <<< "X: int = \"a\"  # as in $c"; fails "3l1 and the error beside it is reported" "reportAssignmentType"; says "quotes an excuse" && bad "3l2 $c" || ok "3l2 with no word of a quote"
done
put src/w.py <<< "X: int = \"a\"  # \`pyright: ignore\` as in $I"; fails "3m one that is meant, after a quote, is still asked for its reason" "gives no reason (reportAssignmentType)" "say why after its codes"
put src/w.py <<< 'X: int = "a"  # as in `# type: ignore[a]`  # type: ignore[a]'; fails "3m1 and so is a type: ignore that is quoted and meant too" "Excuse a type error by its rule"
python3 - "$DC/files/scripts" <<'P' && ok "3n each form the checker obeys is seen, on a line and over a file, and none that it does not" || bad "3n"
import sys
sys.path.insert(0, sys.argv[1])
import lint
obeyed = ["", " why", "[]", "[a]", " [a]", "\t[a-b, c_1]", "[ty:x]", "[a:b, c]", "[a] [<b>]"]   # as tried on basedpyright 1.40.3 (TD-444)
void = ["`", "[<a>]", " [<a>]", "[a.b]", " [a.b] why", "[a", " [a", "d"]
wrong = [f for f in obeyed + void if bool(lint.type_excuses(f"X = 1  # type: ignore{f}\n")[0]) != (f in obeyed)
         or bool(lint.type_excuses(f"# type: ignore{f}\nX = 1\n")[1]["# type: ignore", ""]) != (f in obeyed)]
rules = {"[a]": ["a"], " [a-b, c_1]": ["a-b", "c_1"], "[a:b]": [], "[<a>]": [], "[a, <b>]": [], "[a.b]": []}
wrong += [f for f, want in rules.items() if [e.rule for e in lint.type_excuses(f"X = 1  # pyright: ignore{f}\n")[0]] != want]
sys.exit(f"read wrongly: {wrong}" if wrong else 0)
P

# 3o. a comment of its own at the top of a file that only quotes `# type: ignore`, which is then one over the whole file (TD-463)
typed
for c in '`# type: ignore[x]`' '"# type: ignore[x]" here' '`# type: ignore `'; do
  printf '# as in %s\nX: int = "a"\n' "$c" | put src/w.py; fails "3o one over a file that quotes $c, which the checker obeys, fails with the cure that fits" "src/w.py:1: \`# as in $c\` quotes an excuse" "quote it without its \`#\`"
  says "over the whole file" || says "imported but unused" || says "reportAssignmentType" && bad "3o1 $c" || ok "3o1 and not as an excuse that is meant, nor is the error it hides reported"
done
save x -m "Lint-change: a try"; fails "3o2 and no trailer lets it through" "src/w.py:1: \`# as in" "quotes an excuse"
g reset -q --hard origin/main
for c in '`# type: ignore`' '`# type: ignore[<rule>]`' '`# pyright: basic`'; do
  printf '# as in %s\nX = 1\n' "$c" | put src/w.py; passes "3p one over a file that quotes $c, which the checker does not obey, passes"
done
printf '# as in `# type: ignore[a]`  # type: ignore[a]\nX: int = "a"\n' | put src/w.py; fails "3q one that is quoted and meant too is still one over a file" "over the whole file, one more than the merge-base has"
printf '# as in `# type: ignore[x]`\nX: int = "a"\n' | put src/w.py; save x; g update-ref refs/remotes/origin/main HEAD
g mv src/w.py src/v.py; printf 'Z = 1\n' >> "$R/src/v.py"; passes "3r a quote that was there is not asked, in a renamed file too"; save x; g update-ref refs/remotes/origin/main HEAD
printf '# as in `# type: ignore[x]`\nX: int = "a"\n' | put src/w.py; fails "3r1 and one more of it is, alone" "src/w.py:1:" "quotes an excuse"; says "src/v.py:1" && bad "3r2" || ok "3r2 with the old one not named"
rm "$R/src/w.py"; printf '# as in `# type: ignore[x]`\nX: int = "a"\n' | put src/a0.py; fails "3r3 nor where the new one sorts ahead of it" "src/a0.py:1:" "quotes an excuse"; says "src/v.py:1" && bad "3r4" || ok "3r4 with the old one not named"
printf '# type: ignore[x]\nX: int = "a"\n' | put src/v.py; save x -m "Lint-change: a try"; fails "3r5 and one added as the old one is made real is asked too, whatever the trailer" "src/a0.py:1:" "quotes an excuse"

# 4. what was there is not asked, until its line changes
repo; python; printf 'X: int = "a"  # type: ignore[assignment]\nY: int = "a"  # pyright: ignore[reportAssignmentType]\n' | put src/o.py; run --baseline; main
sed -i '1i Z = 1' "$R/src/o.py"; passes "4 an old excuse that moves is not asked"
sed -i 's/^X: int = "a"/X: int = "b"/' "$R/src/o.py"; fails "4a and is once its line changes" 'src/o.py:2: `# type: ignore[assignment]`'
g mv src/o.py src/p.py; swap src/p.py '"b"' '"a"'; passes "4b nor in a renamed file"
finish
