# Sourced by tests/test_secrets_ask.sh and tests/test_secrets_ask_ledger.sh after secrets_repo.sh (TD-378, TD-435): pairs of made
# repos with a board, a made record of what this machine asked, and the days counted back from today.
if [ -e /.dockerenv ] || [ -e /run/.containerenv ]; then echo "SKIP: --ask does nothing in a container"; echo "---- 0 passed, 0 failed"; exit 0; fi
unset AGENT_NAME   # who a Log names, where a session has one
EDIT="$S/board_edit.py"; NUDGE="$S/nudge_user_attention.py"
ago() { date -d "$1 days ago" +%F; }
INST="I'll install it"; OFFA="Turn the search off for this repo"; LATER="Not yet"
export PATH="$BARE"   # no scanner, but where a case says so

mkboard() {   # <dir>: a repo with a v3 board, on a bare origin
    git init -q --bare -b main "$1.git"; git clone -q "$1.git" "$1" 2>/dev/null; git -C "$1" checkout -q -b main 2>/dev/null
    mkdir -p "$1/docs/user_attention"
    printf '# board\n\nLedgerboard: 3\n\nPeople: Pat\n' > "$1/docs/user_attention/README.md"
    printf '# board\n\nLedgerboard: 3\n\nThis board is the directory [user_attention/](user_attention/), one file per item (ledgerboard v3.0).\n' > "$1/docs/user_attention.md"
    git -C "$1" add -A; git -C "$1" commit -qm base; git -C "$1" push -q origin main 2>/dev/null
}
mkboard "$TMP/tmpl"
# fresh: a new pair of repos, a and b, with a roster that lists them and no record; each case has its own directory
nth=0
fresh() {
    local x; nth=$((nth+1)); C="$TMP/case$nth"; A="$C/a"; B="$C/b"
    export AGENT_CADENCE_REG_DIR="$C/reg"; REC="$C/reg/secrets-asked.json"; mkdir -p "$C/reg"
    for x in a b; do cp -r "$TMP/tmpl" "$C/$x"; cp -r "$TMP/tmpl.git" "$C/$x.git"; git -C "$C/$x" remote set-url origin "$C/$x.git"; done
    printf '%s\n%s\n' "$A" "$B" > "$C/reg/repos.txt"
}
ask() { out=$(cd "$1" && "$CS" --ask 2>&1); rc=$?; }
line() { ln=$(cd "$1" && python3 "$NUDGE" --report --due-only --own-board docs/user_attention.md "${@:2}" 2>/dev/null | grep -i betterleaks); }
nitems() { [ ! -d "$1/docs/user_attention" ] && echo 0 || find "$1/docs/user_attention" -maxdepth 1 -name '20*.md' | wc -l; }
item_of() { find "$1/docs/user_attention" -maxdepth 1 -name '20*.md'; }
dirty() { git -C "$1" status --porcelain; }
land() { git -C "$1" add -A; git -C "$1" commit -qm "${2:-board}" >/dev/null; git -C "$1" push -q origin HEAD:main 2>/dev/null; git -C "$1" fetch -q; }
# question <repo> <days ago filed> [<answer> <days ago>] : one on its board at origin, in the record; sets id
question() {
    id="$(ago "$2")-$(printf '%08x' $((RANDOM * 65536 + RANDOM)))"
    "$EDIT" add --board "$1/docs/user_attention.md" --no-commit --id "$id" --today "$(ago "$2")" --kind decide --text "**Install it?**" --context "cadence.md §7.20" \
        --due "$(ago "$2")" --answer "$INST — you install it" --answer "$OFFA — a session turns it off" --answer "$LATER — a session asks again" --default 0 \
        --detail '{"context": "c.", "question": "q?", "recommended": "r."}' >/dev/null || bad "fixture: add"
    [ $# -lt 3 ] || "$EDIT" decide --board "$1/docs/user_attention.md" --no-commit --id "$id" --answer "$3" --by Pat --today "$(ago "$4")" >/dev/null || bad "fixture: decide"
    land "$1"; record "$1" "$id" "$(ago "$2")"
}
close() { "$EDIT" done --board "$1/docs/user_attention.md" --no-commit --id "$2" --today "$(ago "$3")" >/dev/null || bad "fixture: done"; land "$1"; }
record() {
    python3 - "$REC" "$@" <<'PY'
import json, os, sys
p, root, i, filed = sys.argv[1:]
d = json.load(open(p)) if os.path.exists(p) else {"questions": []}
d["questions"].append({"root": root, "id": i, "filed": filed})
json.dump(d, open(p, "w"))
PY
}
listed() { python3 -c 'import json,sys; print(" ".join(q["id"] for q in json.load(open(sys.argv[1]))["questions"]))' "$REC"; }
isopen() { [ -f "$1/docs/user_attention/$2.md" ]; }
unknown() {   # <label> <repo> <fixed string>
    local n0; n0=$(nitems "$2"); line "$2"; ask "$2"
    [ "$rc" = 4 ] && grep -qF "$3" <<< "$out" && grep -qF "cannot be read" <<< "$out" && grep -qF "⚠ not known whether the person was asked about betterleaks on this machine: " <<< "$ln" && grep -qF "$3" <<< "$ln" \
      && [ "$(nitems "$2")" = "$n0" ] && [ -z "$(dirty "$2")" ] && ok "7 $1: said by both, nothing written" || bad "7 $1: rc=$rc $out / $ln"
}
