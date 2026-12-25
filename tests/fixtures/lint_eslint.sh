# Sourced after lint_repo.sh by the tests/test_lint_js*.sh (TD-334): a fixture repo on the set 2027-02 with one package, `web`, that has
# ESLint. That is eslint/eslint, which replays the real one's answers, unless ESLINT_MODULES names a `node_modules` that holds a real one.
MODULES="$TMP/modules"; mkdir -p "$MODULES/.bin"
if [ -n "${ESLINT_MODULES:-}" ]; then
  for m in "$ESLINT_MODULES"/*; do ln -s "$m" "$MODULES/"; done
  ln -s "$ESLINT_MODULES/.bin/tsc" "$MODULES/.bin/tsc"
  if [ -n "${ESLINT_CAPTURE:-}" ]; then export ESLINT_REAL="$ESLINT_MODULES/.bin/eslint"; ln -s "$DC/tests/fixtures/eslint/eslint" "$MODULES/.bin/eslint"
  else ln -s "$ESLINT_MODULES/.bin/eslint" "$MODULES/.bin/eslint"; fi
else
  unset ESLINT_REAL; ln -s "$DC/tests/fixtures/eslint/eslint" "$MODULES/.bin/eslint"
fi
EVER=$("$MODULES/.bin/eslint" --version | tr -d v)
conf() { { echo '[lint]'; echo 'set = "2027-02"'; printf '%s\n' "$@"; } | put docs/cadence.toml; }
config() { put "${1:-web}/eslint.config.mjs" <<'E'
import tseslint from "typescript-eslint";
export default [
  { ignores: ["ignored/**"] },
  { files: ["**/*.js", "**/*.jsx"], rules: { "no-empty": ["error", { allowEmptyCatch: true }], "no-debugger": "off" } },
  { files: ["**/*.ts", "**/*.tsx"], languageOptions: { parser: tseslint.parser } },
];
E
}
js() { repo "$@"; echo node_modules | put .gitignore; mkdir -p "$R/web"; ln -s "$MODULES" "$R/web/node_modules"; rm "$R/ruff.toml"; config; g add web/eslint.config.mjs; }   # js [LINE…]: no Python, nothing committed
cx() { local i; for i in "$@"; do printf 'export function %s(x) {\n' "$i"; seq 1 10 | sed 's/.*/  if (x === &) return "&";/'; printf '  return x;\n}\n'; done; }   # cx NAME…: functions of complexity 11
old() { js "$@"; cx one two | put web/src/a.ts; run --baseline; main; }   # a repo whose main has two of them on record
record() { is docs/lint-suppressions.json "$1" "$2"; }
none() { [ ! -e "$R/docs/lint-suppressions.json" ] && ok "$1" || { out=$(cat "$R/docs/lint-suppressions.json"); bad "$1"; }; }
unchecked() { local m="$1" w; run; shift; for w in "$@"; do says "$w" || { bad "$m (no '$w')"; return; }; done; [ "$rc" = 2 ] && says "lint.py: not checked" && ok "$m" || bad "$m"; }
TWO=$'{\n  "web/src/a.ts": {\n    "complexity": 2\n  }\n}'
