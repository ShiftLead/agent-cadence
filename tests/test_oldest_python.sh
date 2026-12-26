#!/usr/bin/env bash
# The oldest Python that README.md's Requirements name can parse every `*.py` file git tracks under files/scripts and
# launcher, the vendored ledgerboard among them (TD-436). README.md is the one place the version is read from. ruff says
# what that Python cannot read, so none so old is needed here; with no ruff it is a SKIP, which fails under CI (lint_repo.sh).
#
# Not held: the Python inside a shell script; and a name the standard library or a module gained later, which parses.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"

# parses ROOT: sets out and rc; rc 0 only when every file was read and parses, and out then ends in how many there were
parses() {
  local root="$1" d v files=() found
  rc=1
  v=$(sed -nE 's/^- .*\bPython 3\.([0-9]+) or later.*/\1/p' "$root/README.md")
  [[ "$v" =~ ^[0-9]+$ ]] || { out="README.md does not name one oldest Python ('- … Python 3.N or later'): '$v'"; return; }
  for d in files/scripts launcher; do
    mapfile -d '' -t found < <(git -C "$root" ls-files -z -- "$d/*.py")
    [ ${#found[@]} -gt 0 ] || { out="no tracked *.py under $d: nothing was checked"; return; }
    files+=("${found[@]}")
  done
  # --isolated: ruff.toml's extend-exclude and any noqa setting stay out of it. E9 is the syntax, which ruff reports whatever is selected.
  out=$(cd "$root" && ruff check --isolated --no-cache --output-format concise --target-version "py3$v" --select E9 -- "${files[@]}" 2>&1); rc=$?
  out+=$'\n'"${#files[@]} files, Python 3.$v"
}

parses "$DC"
[ "$rc" = 0 ] && ok "1 every script parses on the oldest Python the README names ($(tail -n1 <<< "$out"))" || bad "1 a script does not parse there"

# --- the check itself, on a copy of the same files with one thing changed; its README names 3.11, whatever ours comes to name ---
copy() {
  R="$TMP/copy"; rm -rf "$R"; mkdir -p "$R"
  (cd "$DC" && git ls-files -z -- README.md ruff.toml 'files/scripts/*.py' 'launcher/*.py' | xargs -0 cp --parents -t "$R") \
    && sed -i -E 's/Python 3\.[0-9]+ or later/Python 3.11 or later/' "$R/README.md" && git init -q "$R" && git -C "$R" add -A
}
caught() {   # caught NAME FILE TEXT [SETTING] — with TEXT at FILE's end, the check fails and names that line, whatever SETTING ruff.toml opens with
  copy; [ -z "${4:-}" ] || sed -i "1i $4" "$R/ruff.toml"
  printf '%s\n' "$3" >> "$R/$2"; parses "$R"
  [ "$rc" = 1 ] && grep -qE "^$2:$(wc -l < "$R/$2"):[0-9]+: invalid-syntax" <<< "$out" && ok "$1" || bad "$1"
}
QUOTES="X = f\"{'a' + f\"{1}\"}\""   # the fault lint.py held: only 3.12 reads it
caught "2 an f-string that reuses its quotes is caught in a script" files/scripts/forge.py "$QUOTES"
caught "2a and in the launcher" launcher/words.py "$QUOTES"
caught "2b and in the vendored package, which the linter skips" files/scripts/ledgerboard/board.py "$QUOTES"
caught "2c so is a type parameter, 3.12's too" files/scripts/lint.py 'def g[T](x: T) -> T: return x'
caught "2d a noqa does not excuse it" files/scripts/forge.py "$QUOTES  # noqa"
caught "2e nor does a ruff.toml that leaves the file out even where it is named" files/scripts/ledgerboard/board.py "$QUOTES" "force-exclude = true"

copy; printf '%s\n' "$QUOTES" >> "$R/launcher/words.py"; sed -i 's/Python 3\.11 or later/Python 3.12 or later/' "$R/README.md"; parses "$R"
[ "$rc" = 0 ] && says "Python 3.12" && ok "3 the version is the README's: with 3.12 there, the same line passes" || bad "3 the README's version"

# a check that could not look is no pass
copy; sed -i 's/Python 3\.11 or later/a recent Python/' "$R/README.md"; parses "$R"
[ "$rc" != 0 ] && says "does not name one oldest Python" && ok "4 a README that names no version fails, and says so" || bad "4 no version"
copy; g rm -rqf launcher; parses "$R"
[ "$rc" != 0 ] && says "no tracked *.py under launcher" && ok "4a so does a folder with nothing tracked" || bad "4a nothing tracked"
copy; rm "$R/launcher/words.py"; parses "$R"
[ "$rc" != 0 ] && ok "4b and a tracked file that cannot be read" || bad "4b a file that cannot be read"
finish
