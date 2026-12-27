#!/usr/bin/env bash
# lint.py against a pull request's merge-base (TD-331): the record only shrinks, a changed function gives its hints, and
# where the merge-base comes from. tests/test_lint_pr_settings.sh holds the rest. The design is
# docs/plans/2026-12-17-recommended-lint-set-and-baseline.md, §3.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"

# 1. the first baseline
repo; put src/a.py <<< 'X = 1'; g rm -q --cached -r . 2>/dev/null; rm "$R/docs/cadence.toml"; main; conf; code; save "code"; g update-ref refs/remotes/origin/main HEAD
conf; run --baseline; save "take the set"
fails "1 a first baseline with no trailer fails" "BLE001: 1 recorded here, and 0 at the merge-base" "src/a.py:" "Cure a new fault; do not record it." "Lint-change: <why>"
g commit -q --amend -m "take the set" -m "Lint-change: a first baseline"; export CADENCE_PRECHECK_NOTE="$TMP/note"; passes "1b with its trailer it passes"
says "Lint-change: a first baseline" && grep -qx "lint-change +8 -0 fn 0" "$TMP/note" && ok "1c and leaves its note" || { out="$out$(cat "$TMP/note")"; bad "1c"; }
rm "$TMP/note"; unset CADENCE_PRECHECK_NOTE; recorded; passes "1d a branch that changes nothing passes"
export CADENCE_PRECHECK_NOTE="$TMP/note"; run; [ ! -e "$TMP/note" ] && ok "1e and leaves no note" || bad "1e"; unset CADENCE_PRECHECK_NOTE

# 2. an excused line may move, be indented again or be edited; a marker may not be added
swap src/a.py '    try:\n        return 1 // x\n    except Exception:  # noqa: BLE001  [cadence-baseline: BLE001]\n        return 0\n' '    if x:\n        try:\n            return 2 // x\n        except Exception as e:  # noqa: BLE001  [cadence-baseline: BLE001]\n            return len(str(e))\n    return 1\n'
passes "2 an excused line indented again and edited passes"
back; printf 'import os  # noqa: F401  [cadence-baseline: F401]\n' | put src/b.py
fails "2b a marker added with none removed fails" "F401: 1 recorded here, and 0 at the merge-base" "src/b.py:1"
save x -m "Lint-change:  "; fails "2c a trailer with no reason is none" "F401: 1 recorded"
g reset -q --hard HEAD~1; put src/b.py <<< 'import os'; fails "2d a new fault fails" "src/b.py:1:8: F401"; back
main_moves() { g checkout -q --detach origin/main; "$@"; save "main moves"; g update-ref refs/remotes/origin/main HEAD; g checkout -q topic; }
cleaned() { run --fix-stale; swap src/a.py 'except Exception:  # noqa: BLE001  [cadence-baseline: BLE001]' 'except ZeroDivisionError:'; }
main_moves cleaned; put src/c.py <<< 'X = 1'; save c
passes "2e a branch behind its base is held to the merge-base, not to the base's tip"
g merge -q --no-edit origin/main; passes "2f and one that merged its base in sees only its own changes"
recorded; ln -s a.py "$R/src/link.py"; echo 'line-length = 90' | put conf/r.cfg; ln -s conf/r.cfg "$R/ruff.toml"; save x; g update-ref refs/remotes/origin/main HEAD
put src/b.py <<< 'X = 1'; passes "2g links to a recorded file and to a config are read alike on both sides"
recorded; echo 'import os' >> "$R/src/a.py"
for f in .gitignore src/.ignore; do put $f <<< 'a.py'; fails "2h a tracked file hidden by $f fails" "src/a.py: git tracks it, and an ignore file hides it"; rm "$R/$f"; done
back; put scripts/b.py <<< 'import os'; own 'include = ["src/**/*.py"]' | put ruff.toml; main; passes "2i one the config's own include leaves out is the repo's choice"
# an untracked folder's ruff config is no part of the repo, whatever the folder is called (TD-383)
recorded; put old/b.py <<< 'import os'; put lib/env/c.py <<< 'X = 1'; own 'extend-exclude = ["old"]' | put ruff.toml; printf 'env/\nout*\n' | put .gitignore; g add -Af; main
for d in env 'out[b]{x' 'out\z/in'; do printf '[tool.ruff]\nnonsense = 1\n' | put "$d/pyproject.toml"; done
put out1/ruff.toml <<< 'nonsense = 1'; put out2/.ruff.toml <<< 'nonsense = 1'; : > "$R/$(printf 'out\xff.log')"   # and a name that is not UTF-8
fails "2j a tracked file in a folder called as the untracked one is still found" "lib/env/c.py: git tracks it, and an ignore file hides it"
g rm -q --cached lib/env/c.py; rm -r "$R/lib"; passes "2k an ignored folder's broken config stops nothing, with a tracked file the config leaves out"
g check-ignore -q env/pyproject.toml && (cd "$R" && ! ruff check --no-respect-gitignore . >/dev/null 2>&1) && ok "2l and it would stop ruff" || bad "2l"
echo 'a.py' >> "$R/.gitignore"; fails "2m a hidden tracked file fails beside it" "src/a.py: git tracks it, and an ignore file hides it"

# 3. a changed function gives its hints
recorded
for t in 'return a + b|return a - b|f' 'Say it.|Say it again.|f' '    b,|    b=1,|f' ': return x  #|: return x or 1  #|one' 'class C:\n|class C:\n    y = 1\n\n|-' '# a comment|# another|-' \
         '        return x\n|        return x + 1\n|C.m' '        return x\n|        def inner() -> int:\n            return 1\n        return inner()\n|C.m'; do
  IFS='|' read -r a b want <<< "$t"; swap src/a.py "$a" "$b"
  if [ "$want" = - ]; then passes "3 '$a' to '$b' changes no function"
  else fails "3 '$a' to '$b'" "\`$want\` is changed or new here" "Give a function you change the types"; [ "$(grep -c 'is changed or new' <<< "$out")" = 1 ] || bad "3 '$a': another function too"; fi
  back
done
swap src/a.py 'def one(' 'def two('; fails "3b a function given another name is new" "\`two\` is changed"; back
python3 - "$R/src/a.py" <<'P'
import sys
s = open(sys.argv[1]).read(); i, j = s.index("def f("), s.index("def one(")
open(sys.argv[1], "w").write(s[:i] + s[j:] + "\n\n" + s[i:j].rstrip() + "\n")
P
passes "3c one moved within its file is not changed"; back
g mv src/a.py src/moved.py; passes "3d nor is one whose file was renamed"; g reset -q --hard
swap src/a.py 'def one(x): return x  # noqa: ANN001, ANN201  [cadence-baseline: ANN001, ANN201]' 'def one(x): return x or 1  # noqa: ANN001, ANN201 a plugin decides'
passes "3e an excuse with a reason on a changed function is the review's to read"
back; swap src/a.py 'return a + b' 'return a - b'; save x -m "Lint-change: a rename over the tree"; passes "3f with the trailer it passes"
says "lint-change +0 -0 fn 1" && ok "3g and is counted" || bad "3g"

# 7. where the base comes from
recorded; printf 'import os  # noqa: F401  [cadence-baseline: F401]\n' | put src/b.py; save x; H=$(g rev-parse HEAD); g update-ref refs/remotes/origin/dev HEAD
run --base dev; [ "$rc" = 0 ] && ok "7 --base names the branch" || bad "7"
run --base gone; [ "$rc" = 2 ] && says "gone and HEAD have no merge-base" && ok "7b a base that cannot be read stops the run" || bad "7b"
CADENCE_PR_HEAD=$H run; [ "$rc" = 2 ] && says "CADENCE_PR_BASE does not say" && ok "7c so does a head with no base" || bad "7c"
CADENCE_PR_BASE=refs/remotes/origin/main CADENCE_PR_HEAD=$H run; [ "$rc" = 1 ] && says "F401: 1 recorded" && ok "7d the precheck's two names are read" || bad "7d"
g checkout -q -B main; run; [ "$rc" = 0 ] && says "not compared with a merge-base (this is main, not a pull request)" && ok "7e on the default branch nothing is compared, and that is said" || bad "7e"
g checkout -q --detach origin/main; run; [ "$rc" = 0 ] && says "this is main" && ok "7f nor on a commit of it, as under precheck.py --commit" || bad "7f"
g checkout -q topic; g update-ref -d refs/remotes/origin/main; g update-ref -d refs/remotes/origin/dev; run; [ "$rc" = 0 ] && says "there is no origin/main here" && ok "7g nor with no origin" || bad "7g"
[ -z "$(g status --porcelain --ignored)" ] && ok "7h a run writes nothing" || bad "7h"

finish
