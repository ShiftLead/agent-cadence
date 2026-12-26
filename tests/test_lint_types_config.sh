#!/usr/bin/env bash
# The type checker's config, as lint.py reads and judges it, an import it does not find, and the files it leaves out (TD-333; see
# test_lint_types.sh). Offline.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"
. "$DC/tests/fixtures/lint_types.sh"

# 1. a config that cannot be judged by
typed; cfg ', "foo": 1'; unchecked "1 a key the checker does not know: not checked" 'unrecognized setting "foo"'
cfg ', "reportCallIssue": "nope"'; unchecked "1a a value it does not know" '"reportCallIssue" entry must be'
put pyrightconfig.json <<< '{"typeCheckingMode": '; unchecked "1b one that does not parse" "pyrightconfig.json: it is not plain JSON"
put pyrightconfig.json <<< "{$G, // why
}"; unchecked "1c one with a comment" "no comments"
rm "$R/pyrightconfig.json"; put pyproject.toml <<< $'[tool.pyright]\n[tool.basedpyright]'; unchecked "1d both tables" "reads neither"
back; put pyrightconfig.json <<< '{"typeCheckingMode": "off"}'; rm "$R/pyproject.toml"
fails "1e each line it lacks is named" 'add `"typeCheckingMode": "basic"`, or a stricter level' 'add `"reportIgnoreCommentWithoutRule": "error"`' 'add `"reportUnnecessaryTypeIgnoreComment": "error"`' 'add `"pythonVersion": "'
back; for v in false '"none"' '"hint"'; do cfg ", \"reportMissingImports\": $v"; fails "1f reportMissingImports $v fails" 'take `reportMissingImports` out'; done
cfg ', "executionEnvironments": [{"root": "src", "reportMissingImports": "none", "reportIgnoreCommentWithoutRule": false}]'
fails "1g and in an entry of its own" 'take `reportMissingImports` out in entry 1' 'take `reportIgnoreCommentWithoutRule` out in entry 1'
cfg ', "extends": "other.json"'; fails "1h so does extends" '`extends` names another file'
cfg ', "baselineFile": "own.json"'; fails "1i and a record of the config's own" 'take `baselineFile` out'

# 2. the config in pyproject.toml, under either name
for t in pyright basedpyright; do
  repo; two; { printf '[project]\nname = "x"\nrequires-python = ">=3.9"\n[tool.%s]\n' "$t"; tr -d '"' <<< "$G" | sed 's/, /\n/g; s/: \([a-z]*\)/ = "\1"/g'; } | put pyproject.toml
  run --baseline; [ "$rc" = 0 ] && [ ! -e "$R/pyrightconfig.json" ] && [ "$(rules)" = "$BOTH" ] && passes "2 [tool.$t] is the config, and none is written over it" || bad "2 $t"
done
echo 'foo = 1' >> "$R/pyproject.toml"; unchecked "2a an unknown key there: not checked" 'unrecognized setting "foo"'

# 3. an import that is not found
repo; python; put a.py <<< $'import nothere\nimport re\n\nprint(nothere.x, re.match("a", "b").start())'; run --baseline
[ "$rc" = 2 ] && says "does not have nothere (a.py:1)" && says 'Run `lint.py` after the install' && [ ! -e "$R/pyrightconfig.json" ] && [ ! -e "$R/docs/lint-types.json" ] && [ ! -e "$R/docs/lint-baseline.json" ] \
  && ok "3 --baseline refuses, naming the module, and leaves nothing behind" || bad "3"
sed -i 's/, nothere.x//; s/^import nothere/import os/; s/^print(/print(os.sep, /; s/nothere.x, //' "$R/a.py"; run --baseline; main; sed -i 's/^import os/import nothere/; s/os.sep/nothere.x/' "$R/a.py"
fails "3a and the check fails, naming it" "does not have nothere (a.py:1)"
put docs/lint-types.json <<< '{"files": {"./a.py": [{"code": "reportMissingImports", "range": {"startColumn": 7, "endColumn": 14, "lineCount": 1}}, {"code": "reportOptionalMemberAccess", "range": {"startColumn": 41, "endColumn": 46, "lineCount": 1}}]}}'
fails "3b one written into the record by hand is no excuse" "does not have nothere"

# 4. what the config leaves out, and a file no longer checked
typed; put tests/test_a.py <<< 'x: int = "a"'; cfg ', "exclude": ["tests"]'; run
says "1 file(s) the type checker did not read" && ! says "tests/test_a.py" && ok "4 exclude leaves the tests out of the checker alone, and that is said" || bad "4"
cfg ', "include": ["src"]'; run; says "tests/test_a.py:1:10: reportAssignmentType" && ok "4a include does not: the files are named to it" || bad "4a"
put src/c.py <<< 'y = 1'; cfg ', "exclude": ["src/a.py"]'; rm -r "$R/tests"; run; says "docs/lint-types.json holds errors that are cured, or in a file no longer checked" && ok "4b the record of a file it leaves out is stale" || bad "4b"
run --fix-stale; [ "$rc" = 0 ] && [ "$(rules)" = none ] && ok "4c and goes" || bad "4c"
back; put src/c.py <<< 'y = 1'; conf 'skip = ["src/a.py"]'; run; says "reportOptionalMemberAccess 1, reportReturnType 1" && says "no longer checked" && ok "4d so is that of a skipped file" || bad "4d"
typed; cfg ', "exclude": ["src"]'; run --fix-stale; save x -m "Lint-change: a try"; passes "4e with every file left out it still answers"; says "1 file(s) the type checker did not read" && [ "$(rules)" = none ] && ok "4f and says so" || bad "4f"
finish
