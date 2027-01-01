#!/usr/bin/env bash
# doc_check.py (TD-478, cadence.md §7.22): the documents that have grown too long, what nothing refers to, and the dead references, on a
# small repo; and the settings that say the limits. Most cases put a stand-in for rumdl on PATH, which finds nothing unless told to; 8 runs
# the real one (at the version .github/workflows/ci.yml installs), and is a SKIP without it, which fails under CI. Offline.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$DC/files/scripts/doc_check.py"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$TMP/bin" "$TMP/none"
REAL=$(command -v rumdl)
PASS=0; FAIL=0; out=""; rc=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); echo "    rc=$rc"; head -n 20 <<< "$out" | sed 's/^/    /'; }

# the stand-in: notes how it was called, prints $FOUND (default: nothing found) and exits $RUMDL_RC
cat > "$TMP/bin/rumdl" <<'S'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$CALLED"
echo "${FOUND:-[]}"; [ -z "${SAID:-}" ] || echo "$SAID" >&2
exit "${RUMDL_RC:-0}"
S
chmod +x "$TMP/bin/rumdl"; export CALLED="$TMP/called"
for t in git python3 bash; do ln -s "$(command -v $t)" "$TMP/none/$t"; done   # a PATH with no rumdl
R="$TMP/repo"
new()   { rm -rf "$R"; git init -q "$R"; }
put()   { mkdir -p "$(dirname "$R/$1")"; cat > "$R/$1"; }
conf()  { printf '%s\n' "$@" | put docs/cadence.toml; }
words() { python3 -c 'import sys; print(" ".join(["w"] * int(sys.argv[1])))' "$1"; }     # words N
run()   { git -C "$R" add -A; out=$(PATH="$TMP/bin:$PATH" python3 "$SCRIPT" --repo "$R" "$@" 2>&1); rc=$?; }
says()  { grep -qF -- "$1" <<< "$out"; }
# has NAME TEXT…: exit 0 and each text is printed; lacks NAME TEXT…: exit 0 and none is
has()   { local t n="$1"; shift; for t in "$@"; do says "$t" || { bad "$n (no '$t')"; return; }; done; [ "$rc" = 0 ] && ok "$n" || bad "$n"; }
lacks() { local t n="$1"; shift; for t in "$@"; do says "$t" && { bad "$n ('$t' is there)"; return; }; done; [ "$rc" = 0 ] && ok "$n" || bad "$n"; }
# sections FILE: the titles of its sections, one a line, from a limit of 0 on each, which lists nothing as too long
titles() { git -C "$R" add -A; PATH="$TMP/bin:$PATH" python3 - "$SCRIPT" "$R" "$1" <<'P'
import os, sys
sys.path.insert(0, os.path.dirname(sys.argv[1]))
import cadence_config as c, doc_check as d
print("\n".join(s.title for s in d.look(sys.argv[2], c.sources(sys.argv[2])).documents[sys.argv[3]].sections))
P
}

# 1. a repo that sets nothing: the three lists, by the defaults
new
{ echo '# Top'; words 1600; } | put README.md
{ echo '# A'; words 10; echo '## The long part'; words 5200; echo '## Short'; words 5; } | put docs/a.md
{ echo '# B'; words 1600; } | put docs/README.md
{ echo '# An old choice'; words 9000; } | put docs/decisions/x.md
{ echo '# Rules'; words 2100; } | put AGENTS.md
{ echo '# Log'; words 9000; } | tee "$R/CHANGELOG.md" | put docs/ledger/TD-1.md
run
has "1 a repo that sets nothing: three lists, the furthest past in proportion first" "Too long: 3 documents" \
  'README.md — 1,602 words, limit 1,500; longest part "Top"' "AGENTS.md — 2,102 words, limit 2,000" "Named nowhere: 5 documents" "Dead references: none"
[ "$(grep -n 'limit' <<< "$out" | sed 's/ —.*//')" = "2:  README.md
3:  AGENTS.md
4:  docs/a.md" ] && ok "1a in that order" || bad "1a the order"
has "1b the longest part's title, of a document past its limit" 'docs/a.md — 5,223 words, limit 5,000; longest part "The long part"'
lacks "1c a README below the root goes by the general limit, a decision has none, the ledger and a change log are not read" \
  "docs/README.md — 1,602 words, limit" "docs/decisions/x.md — 9,003 words, limit" "TD-1.md" "CHANGELOG.md"
[ "$(words 5000 | cat - <(echo) | wc -w)" = 5000 ] && { echo '# A'; words 4998; } | put docs/a.md; run
lacks "1d a document at its limit is not past it" "docs/a.md — 5,000 words, limit"
git -C "$R" status --porcelain | grep -qv '^A ' && bad "1e it wrote something" || ok "1e it writes nothing"

new; { echo '# M'; words 5001; } | tee "$R/a.markdown" > "$R/B.MD"; run
has "1f every ending of a Markdown file has the general limit" "a.markdown — 5,003 words, limit 5,000" "B.MD — 5,003 words, limit 5,000"
new; printf '\xef\xbb\xbf# Big\r\n\r\nx y\r\n' | put a.md; echo x | put gone.md; printf 'a\0b a.md' | put blob; conf '[docs.section-words]' '"*.md" = 1'
git -C "$R" add -A; rm "$R/gone.md"; out=$(PATH="$TMP/bin:$PATH" python3 "$SCRIPT" --repo "$R" 2>&1); rc=$?
has "1g a byte order mark and CRLF hide no heading; a deleted file is passed over; a file that is no text names nothing" 'a.md:1 — 4 words, limit 1: section "Big"' "Named nowhere: 1 document and 1 section"
printf 'Older\r\n-----\r\nx y z\r\n' | put a.md; git -C "$R" add -A; out=$(PATH="$TMP/bin:$PATH" python3 "$SCRIPT" --repo "$R" 2>&1); rc=$?
has "1g2 nor does CRLF hide one of the older form" 'a.md:1 — 5 words, limit 1: section "Older"'
lacks "1h and the deleted file is in no list" "gone.md"

conf '[docs.words]' '"**/*.md" = 9'; { echo '# M'; words 50; } | put a.markdown; run
has "1i and a repo's line for .md moves it for the others" "a.markdown — 52 words, limit 9"

# 2. whose line wins
new; for f in docs/a.md docs/deep/b.md docs/c.md docs/d.md; do { echo '# T'; words 100; } | put "$f"; done
conf '[docs]' 'skip = ["docs/d.md"]' '[docs.words]' '"docs/*.md" = 50' '"docs/c.md" = 0' '[docs.section-words]' '"docs/deep/**" = 40' '"docs/a.md" = 30'
run
has "2 a repo's line comes before a default, and its last line that matches wins" "Too long: 2 documents" "docs/a.md — 102 words, limit 50"
lacks "2a a limit of 0 is none, and a skipped document is in no list" "docs/c.md — 102 words, limit" "docs/d.md"
has "2b a file both tables match goes by [docs.words]" 'docs/deep/b.md — 102 words, limit 50; longest part "T"'
conf '[docs.words]' '"docs/c.md" = 0' '[docs.section-words]' '"docs/**" = 60' '"docs/deep/**" = 0'
{ echo '# One'; words 70; echo '# Two'; words 70; } | put docs/a.md; run
has "2c a document judged by its sections: each past the limit, none for the whole" 'docs/a.md:1 — 72 words, limit 60: section "One"' 'docs/a.md:3 — 72 words, limit 60: section "Two"'
lacks "2d a 0 there is no limit, and one file is taken out by a [docs.words] line" "deep/b.md:1 — 102 words, limit" "docs/c.md:1"
has "2e what names its sections is looked for all the same" 'docs/deep/b.md:1 — 102 words: section "T"'

# 2f to 2o. the memory index: its lines and bytes, beside its words (TD-534)
IX=docs/claude-memory/MEMORY.md
lines() { python3 -c 'import sys; n, size = map(int, sys.argv[1:]); print(("x" * (size - 1) + "\n") * n, end="")' "$1" "$2"; }   # lines N BYTES: N lines of BYTES each
size()  { python3 -c 'import json, sys
r = [r for r in json.load(sys.stdin)["too_long"] if r["path"] == sys.argv[1]]; i = r and r[0]["index"]
print(len(r), r and r[0]["limit"], i and (i["lines"], i["bytes"], i["passed"], i["first_past"]))' "$IX" <<< "$out"; }
sized() { local n="$1" want="$2"; run --json; [ "$rc" = 0 ] && [ "$(size)" = "$want" ] && ok "$n" || { out="$(size)"; bad "$n"; }; }   # sized NAME WANT
new; lines 201 3 | put "$IX"; lines 300 3 | put docs/other.md; lines 300 3 | put docs/deep/claude-memory/MEMORY.md; run
has "2f an index of 201 short lines is too long, and no other document for its lines" "Too long: 1 document" "  $IX — 201 lines and 603 bytes, limit 200 lines; line 201 is the first past it"
sized "2g --json says the same, with no limit of words passed" "1 None (201, 603, ['lines'], 201)"
lines 100 251 | put "$IX"; run
has "2h one of fewer lines past 25,000 bytes, and the line where they run out" "  $IX — 100 lines and 25,100 bytes, limit 25,000 bytes; line 100 is the first past it"
lines 205 150 | put "$IX"; sized "2i past both: each named, and the first line past either" "1 None (205, 30750, ['lines', 'bytes'], 167)"
run; has "2i2 in the report too" "205 lines and 30,750 bytes, limit 200 lines and 25,000 bytes; line 167 is the first past it"
{ lines 201 10; lines 1 24000; } | put "$IX"; sized "2i3 the lines first, where they run out first" "1 None (202, 26010, ['lines', 'bytes'], 201)"
lines 101 250 | put "$IX"; sized "2i4 a line that ends at the limit is within it" "1 None (101, 25250, ['bytes'], 101)"
{ printf '\xef\xbb\xbf'; lines 1 24999; } | put "$IX"; sized "2i5 a byte order mark is counted" "1 None (1, 25002, ['bytes'], 1)"
lines 200 125 | put "$IX"; sized "2j one at both limits is not listed" "0 [] []"
{ lines 199 3; printf 'no end'; } | put "$IX"; sized "2j2 a last line with no end to it is one line" "0 [] []"
python3 -c 'print("\u00e9" * 12500)' | put "$IX"; sized "2k bytes are counted, not characters" "1 None (1, 25001, ['bytes'], 1)"
python3 -c 'import sys; sys.stdout.buffer.write((b"x" * 124 + b"\r\n") * 200)' | put "$IX"; sized "2k2 and those of the line ends on disk" "1 None (200, 25200, ['bytes'], 199)"
lines 201 3 | put "$IX"; conf '[docs.words]' '"docs/claude-memory/**" = 0'; sized "2l no line of the repo's moves them: a limit of 0 words" "1 None (201, 603, ['lines'], 201)"
conf '[docs.section-words]' '"docs/claude-memory/**" = 9000'; sized "2l2 nor one that judges it by its sections" "1 None (201, 603, ['lines'], 201)"
conf '[docs]' 'skip = ["docs/claude-memory"]'; sized "2m skip leaves it out" "0 [] []"
rm "$R/docs/cadence.toml"; { echo '# M'; words 5100; } | put "$IX"; sized "2n its words are judged as any document's" "1 5000 None"
{ echo '# M'; words 5100; lines 210 3; } | put "$IX"; run
has "2n2 past its words too, one row says both" "Too long: 1 document" "$IX — 5,312 words, limit 5,000; longest part \"M\"; 212 lines and 10,834 bytes, limit 200 lines; line 201 is the first past it"
lines 400 3 | put "$IX"; { echo '# R'; words 1600; } | put README.md; run
[ "$(sed -n 2p <<< "$out" | cut -d' ' -f3)" = "$IX" ] && ok "2o it is ordered by how far past it is, as the rest are" || bad "2o"
lines 100 500 | put "$IX"; run
[ "$(sed -n 2p <<< "$out" | cut -d' ' -f3)" = "$IX" ] && ok "2o2 by its bytes too" || bad "2o2"
lines 201 3 | put "$IX"; for i in {10..21}; do { echo '# T'; words 6000; } | put "docs/$i.md"; done; run
[ "$(grep -c ', limit' <<< "$out")" = 10 ] && has "2p one far down the list is among the ten rows all the same" "Too long: 14 documents" "  $IX — 201 lines and 603 bytes" || bad "2p ten rows"
rm "$R/README.md" "$R/docs/20.md" "$R/docs/21.md"; run
[ "$(grep ', limit' <<< "$out" | sed -n '10p;11p' | cut -d' ' -f3)" = "$IX" ] && has "2p1 one just past the ten too, in the last place" "Too long: 11 documents" || bad "2p1"
rm -r "$R/docs/claude-memory"; run
[ "$(grep -c ', limit' <<< "$out")" = 10 ] && has "2p2 and with none, the ten furthest past" "Too long: 10 documents" || bad "2p2 ten rows"

# 3. what opens a section
new
put docs/a.md <<'M'
# A heading #
**Bold under a heading.** Text that wraps onto a
**bold word** in the middle.

**A bold paragraph: more** and
text

- **a bold item** in a list

  **an indented bold**

```
# in a block

**bold in a block**
```

An older heading
----------------
**never closed

**It wraps
here.** Text
## 4.2 With a [link](x.md) (and a bracket)
M
[ "$(titles docs/a.md)" = "A heading
Bold under a heading
A bold paragraph: more
An older heading
It wraps here
4.2 With a link (and a bracket)" ] && ok "3 a heading and a bold paragraph open one; a wrapped line, a list, a code block and a bold nothing closes do not" \
  || { out=$(titles docs/a.md); bad "3 what opens a section"; }

# 4. what names a section, in the documents judged by their sections
named() {   # named NAME FILE TEXT TITLE — with TEXT in FILE, the section TITLE of docs/d.md is named; without it, it is not
  printf 'nothing\n' | put "$2"; run; says "section \"$4\"" || { bad "$1: listed without it"; return; }
  printf '%s\n' "$3" | put "$2"; run; says "section \"$4\"" && bad "$1" || { [ "$rc" = 0 ] && ok "$1" || bad "$1"; }
  rm "$R/$2"
}
new; conf '[docs.section-words]' '"docs/d.md" = 500'
put docs/d.md <<'M'
# D
## 3. The third
text
## Where it goes (TD-1)
text
## A part
text *A part* and §3.4
**How it is kept: in a file.** Text

**How it is kept: in a file.** Text

**The last word.** Text
M
named "4 a link to its heading" docs/o.md '[x](d.md#a-part)' "A part"
named "4a a link from a program's comment, from the root" src/a.py '# see docs/d.md#a-part' "A part"
named "4b its number after a §" src/a.py '# design §3, there' "3. The third"
named "4b2 its title without its number" docs/o.md 'see *The third*' "3. The third"
named "4c its whole title in italics" docs/o.md 'see *Where it goes (TD-1)*' "Where it goes (TD-1)"
named "4d its title up to a bracket" docs/o.md 'see _Where it goes_.' "Where it goes (TD-1)"
named "4e its title up to a colon" src/a.py '# see *How it is kept*' "How it is kept: in a file"
named "4f a bold paragraph's title, over two lines of a comment" src/a.py $'# see *The last\n# word*' "The last word"
named "4g in a file no list speaks of: a test" tests/t.py '# *The last word*' "The last word"
printf '[x](d.md#a-parts) *a part* §3.1 §30 §3.1cd **The last word** *The last* word*\n' | put docs/o.md; run
has "4h not by itself, a longer number, another anchor, or bold" 'section "A part"' 'section "3. The third"' 'section "The last word"'
new; conf '[docs.section-words]' '"docs/d.md" = 500'; printf '## Same\na\n## Same\nb b\n' | put docs/d.md; echo '[x](d.md#same-1)' | put docs/o.md; run
has "4i the second of a name is its own section" 'docs/d.md:1 — 3 words: section "Same"'
says 'docs/d.md:3' && bad "4j and the link to it names it alone" || ok "4j and the link to it names it alone"

# 5. what names a document
new; for f in link path root url code "sp ace"; do echo '# T' | put "docs/n/$f.md"; done; echo '# T' | put docs/n/self.md; echo '# T' | put docs/n/none.md
printf '[a](n/link.md) [b](/docs/n/root.md) [c](n/sp%%20ace.md)\n' | put docs/o.md; echo 'open("docs/n/code.md")' | put src/a.py
echo 'see https://example.com/x/blob/main/docs/n/url.md and docs/n/path.md' | put notes.txt; echo '[me](self.md)' | put docs/n/self.md; run
has "5 a document that no other file names is listed, one that names itself too" "docs/n/none.md — 2 words" "docs/n/self.md — 1 word" "Named nowhere: 3 documents"
lacks "5a a link, a path from the root, in a program or an address, names one" n/link.md n/path.md n/root.md n/url.md n/code.md "n/sp ace.md"

# 6. dead `§<n> *<title>*`
new; conf '[docs.section-words]' '"docs/d.md" = 500'
printf '# D\n## 3 Kept\nSome **words that stay** here. §3 *Gone from here*\n\n| Page | **a control** |\n' | put docs/d.md
printf '§3 *Kept* §3 *Words that stay* §3 *Page: a control* §3 *Gone away* §3 *Words that stay.* §3 *Words that…* §9 *Not a section*\n`§3 *In code*`\n\na stray ` here\n\n§3 *After a stray*\n\nand ` there\n' | put docs/o.md
printf '```\ncode\n\nmore\n```\n§3 *Between blocks*\n```\nx\n```\n`§3 *In code too*` §3 *After code*\n' | put docs/p.md
printf '# §3 *Gone\n# too*\n' | put src/a.py; echo '§3 *A record*' | put docs/ledger/TD-1.md; run
has "6 a title that the document with that number does not hold is dead" "Dead references: 6" "docs/p.md:10: §3 *After code*" "docs/p.md:6: §3 *Between blocks*" "docs/o.md:6: §3 *After a stray*" "docs/o.md:1: §3 *Gone away*: no such title in docs/d.md" \
  "src/a.py:1: §3 *Gone too*" "docs/d.md:3: §3 *Gone from here*"
lacks "6a not one it holds anywhere, a number of no section, one in code, or one in the ledger" "*Kept*" "stay*" "control*" "*Not a" "*In code*" "*In code too*" "*A record*"

# 7. at most ten rows of each, with the total; --json has them all; what cannot be read
new; conf '[docs.words]' '"docs/**" = 5' '[docs.section-words]' '"many.md" = 5'
for i in {10..22}; do { echo '# T'; words 9; } | put "docs/$i.md"; done; for i in {10..22}; do echo "## S$i"; words 9; done | put many.md; run
[ "$(grep -c 'limit 5' <<< "$out")" = 10 ] && [ "$(grep -c '^  docs/[0-9]*.md — 11 words$' <<< "$out")" = 5 ] && [ "$(grep -c '^  many.md:[0-9]* — 11 words: section' <<< "$out")" = 5 ] \
  && has "7 ten rows of a list, documents and sections alike, and its whole count" "Too long: 13 documents and 13 sections" "Named nowhere: 13 documents and 13 sections" || bad "7 ten rows"
for i in {10..22}; do echo "## 3 T"; echo "§3 *Lost $i*"; done | put many.md; printf '# T\n%s' "$(words 99)" | put docs/21.md; run
[ "$(grep -c '§3 \*Lost' <<< "$out")" = 10 ] && has "7' ten dead references too" "Dead references: 13" || bad "7' ten dead"
[ "$(sed -n '/^Named/{n;p}' <<< "$out")" = "  docs/21.md — 101 words" ] && ok "7'' what is named nowhere, the longest first" || bad "7'' longest first"
{ echo '# T'; words 9; } | put docs/21.md; for i in {10..22}; do echo "## S$i"; words 9; done | put many.md
run --json
[ "$rc" = 0 ] && python3 -c 'import json, sys
d = json.load(sys.stdin); assert len(d["too_long"]) == 26 and len(d["named_nowhere"]) == 26 and d["links"] == {"checked": True, "why": ""}, d' <<< "$out" && ok "7a --json has every row" || bad "7a"
conf '[docs.words]' '"docs/**" = "many"'; run
[ "$rc" = 2 ] && says "[docs.words] 'docs/**' must be a whole number of words" && ok "7b a setting that cannot be read: exit 2, and why" || bad "7b"
out=$(PATH="$TMP/bin:$PATH" python3 "$SCRIPT" --repo "$TMP/home" 2>&1); rc=$?
[ "$rc" = 2 ] && says "is in no git repository" && ok "7c outside a repo: exit 2" || bad "7c"

# 8. links: by the stand-in, by no rumdl, and by the real one
new; printf '# T\n' | put ./-a.md; echo '# T' | put docs/ledger/TD-1.md; echo 'disable = ["MD057"]' | put .rumdl.toml; run --links
[ "$rc" = 0 ] && says "no dead links in 1 document" && [ "$(tail -n3 "$CALLED")" = "--
-a.md
docs/ledger/TD-1.md" ] && grep -qx -- --isolated "$CALLED" && ok "8 --links with none dead: exit 0; the repo's own rumdl settings are left out" || bad "8 $(cat "$CALLED")"
export FOUND='[{"file": "-a.md", "line": 3, "rule": "MD057", "message": "Relative link gone"}, {"file": "-a.md", "line": 2, "rule": "MD057", "message": "Another"}, {"file": "docs/ledger/TD-1.md", "line": 1, "rule": "MD057", "message": "A record"}]' RUMDL_RC=1
run --links; [ "$rc" = 1 ] && [ "$out" = "-a.md:2: Another
-a.md:3: Relative link gone
doc_check: 2 dead links in 1 document" ] && ok "8a a dead one: exit 1, and where, in order; none of a skipped file" || bad "8a"
run; has "8b the report has it, and exits 0" "Dead references: 2" "-a.md:3: Relative link gone"
export FOUND='' RUMDL_RC=2 SAID="error: unexpected argument"
run --links; [ "$rc" = 2 ] && says "links not checked: rumdl failed: exit 2: error: unexpected argument" && ok "8c a rumdl that fails: exit 2, never 0" || bad "8c"
run; has "8d and the report says so" "links not checked: rumdl failed"
export RUMDL_RC=0 FOUND='all good'; run --links; [ "$rc" = 2 ] && ok "8e an answer that is not one is no pass" || bad "8e"
export RUMDL_RC=1 FOUND='[]'; run --links; [ "$rc" = 2 ] && ok "8e2 nor is a fault with nothing found" || bad "8e2"
unset FOUND RUMDL_RC SAID
mkdir -p "$TMP/broken"; ln -s "$TMP/none/git" "$TMP/none/python3" "$TMP/broken/"; printf '#!/no/such\n' > "$TMP/broken/rumdl"; chmod +x "$TMP/broken/rumdl"
out=$(PATH="$TMP/broken" python3 "$SCRIPT" --repo "$R" --links 2>&1); rc=$?
[ "$rc" = 2 ] && says "links not checked: rumdl failed" && ok "8e3 nor one that cannot be started" || bad "8e3"
out=$(PATH="$TMP/none" python3 "$SCRIPT" --repo "$R" --links 2>&1); rc=$?
[ "$rc" = 2 ] && says "links not checked: rumdl is not on PATH" && ok "8f with no rumdl --links exits 2" || bad "8f"
out=$(PATH="$TMP/none" python3 "$SCRIPT" --repo "$R" 2>&1); rc=$?
has "8g and the report says links not checked, with the rest of it" "links not checked: rumdl is not on PATH" "Too long: none"

if [ -n "$REAL" ]; then
  new; printf '# T\n\n`[a](gone1.md)` a[i][j]\n\n```\n[b](gone2.md)\n```\n\n[c](d.md) [d](d.md#a-part)\n' | put docs/o.md; printf '# D\n\n## A part\n' | put docs/d.md
  printf 'disable = ["MD057", "MD051"]\n' | put .rumdl.toml; git -C "$R" add -A
  real() { git -C "$R" add -A; out=$(python3 "$SCRIPT" --repo "$R" --links 2>&1); rc=$?; }
  real; [ "$rc" = 0 ] && ok "8h the real rumdl passes over links in code, and two that lead somewhere" || bad "8h"
  printf '\n[e](gone3.md) [f](d.md#gone4) [g][r]\n\n[r]: gone5.md\n' >> "$R/docs/o.md"; real
  [ "$rc" = 1 ] && says "docs/o.md:11: " && says gone3.md && says gone4 && says gone5.md && says "3 dead links in 2 documents" \
    && ok "8i and finds a missing file, a missing heading and a reference's, whatever the repo's own settings turn off" || bad "8i"
  new; printf '# T\n\n[a](CHANGELOG.md#nope) [b](CHANGELOG.md#t)\n' | put a.md; printf '# T\n\n[c](gone.md)\n' | put CHANGELOG.md; real
  [ "$rc" = 1 ] && says "a.md:3: " && says nope && says "1 dead link in 1 document" && ok "8j a missing heading of a skipped file is found, and that file's own links are not listed" || bad "8j"
  new; python3 -c 'import sys, pathlib
for i in range(1200): (pathlib.Path(sys.argv[1]) / f"{i:04}.md").write_text("# T\n\n[x](%04d.md#nope)\n" % (1199 - i))' "$R"; real
  [ "$rc" = 1 ] && says "1200 dead links in 1,200 documents" && ok "8k in a repo of many documents too" || { out=$(tail -n 2 <<< "$out"); bad "8k"; }
else
  echo "SKIP: rumdl not installed — the links of a real document were not checked (TD-478)."
fi

# 9. the limits are said alike by the settings' reader, the seed, --help and the rule; and the settings' own check
python3 - "$DC" <<'P' && ok "9 the seed, --help and §7.22 say the default limits" || bad "9 the default limits differ"
import re, subprocess, sys, tomllib
from pathlib import Path
root = Path(sys.argv[1]); sys.path.insert(0, str(root / "files/scripts"))
import cadence_config as c
want = dict(c.DOCS_WORDS)
def table(text):
    return tomllib.loads("\n".join(re.search(r"\[docs\.words\][^\n]*\n(.*?)\[docs\.section-words\]", text, re.S)[1].splitlines()))
seed = re.sub(r"^#", "", (root / "files/docs/cadence.toml").read_text(), flags=re.M)
helped = subprocess.run([sys.executable, root / "files/scripts/doc_check.py", "--help"], capture_output=True, text=True, check=True).stdout
rule = subprocess.run([sys.executable, root / "files/scripts/cadence_rule.py", "7.22"], capture_output=True, text=True, check=True).stdout
bad = [n for n, t in (("seed", table(seed)), ("--help", table(helped))) if t != want]
bad += [f"§7.22 {n:,}" for n in want.values() if n and f"{n:,}" not in rule]
print("\n".join(bad)); sys.exit(bool(bad))
P
python3 - "$DC" <<'P' && ok "9a the seed, --help, §7.22 and the sweep's check 4 say the memory index's limits" || bad "9a the memory index's limits differ"
import subprocess, sys
from pathlib import Path
root = Path(sys.argv[1]); sys.path.insert(0, str(root / "files/scripts"))
import cadence_config as c
def run(*cmd):
    return subprocess.run([sys.executable, *cmd], capture_output=True, text=True, check=True).stdout
said = {"seed": (root / "files/docs/cadence.toml").read_text(), "--help": run(root / "files/scripts/doc_check.py", "--help"),
        "§7.22": run(root / "files/scripts/cadence_rule.py", "7.22"), "sweep": (root / "files/docs/procedures/stranded-work.md").read_text()}
want = (c.MEMORY_INDEX, f"past {c.MEMORY_INDEX_LINES} lines or {c.MEMORY_INDEX_BYTES:,} bytes")
bad = [f"{n}: {w}" for n, t in said.items() for w in want if w not in " ".join(t.split())]
bad += ["sweep: the report's DOCUMENTS"] * ("its words, or a memory index's lines and bytes" not in said["sweep"])
print("\n".join(bad)); sys.exit(bool(bad))
P
grep -qF 'grep -l '"'"'^\*\*Why:\*\* From the document figures:'"'"' docs/ledger/*.md' "$DC/files/docs/procedures/stranded-work.md" \
  && grep -qF 'opens with the words *From the document figures:*' "$DC/files/docs/procedures/stranded-work.md" && ok "9b the sweep counts its entries by the words it has them open with" || bad "9b"
python3 - "$DC" <<'P' && ok "9b2 the skill pointers adopt seeds are the ones skipped" || bad "9b2 DOCS_SKIP and sync.sh name different skills"
import re, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1] + "/files/scripts")
import cadence_config as c
seeded = set(re.findall(r'"(\.(?:claude|agents)/skills/[^/"]+)/SKILL\.md"', Path(sys.argv[1], "sync.sh").read_text()))
sys.exit(not seeded or seeded != {g.removeprefix("**/") for g in c.DOCS_SKIP if "/skills/" in g})
P
check() { conf "$@"; out=$(python3 "$DC/files/scripts/cadence_config.py" --repo "$R" --check 2>&1); rc=$?; }
check '[docs]' 'skip = ["docs/old", "a*"]' '[docs.words]' '"docs/{a,b}.md" = 0' '[docs.section-words]' '"docs/**" = 3000'
[ "$rc" = 0 ] && ok "9c cadence_config.py --check passes a [docs] that is right" || bad "9c"
flags() { local n="$1" want="$2"; shift 2; check "$@"; [ "$rc" = 1 ] && says "$want" && ok "$n" || bad "$n"; }
flags "9d and names an unknown key" "[docs] unknown key 'limit'" '[docs]' 'limit = 3'
flags "9e a skip that is no list" "[docs] skip must be a list of glob strings" '[docs]' 'skip = "docs"'
flags "9f a table that is a number" "[docs] words must be a table" '[docs]' 'words = 5'
flags "9g a limit below 0" "[docs.section-words] 'a' must be a whole number of words" '[docs.section-words]' 'a = -1'
flags "9h a limit that is true" "[docs.words] 'a' must be a whole number of words" '[docs.words]' 'a = true'
flags "9i a glob that cannot be read" "[docs.words] the glob 'docs/{a' cannot be read" '[docs.words]' '"docs/{a" = 3'
flags "9i2 a glob that starts with ./, which would match nothing" "[docs.words] './a.md' must be a path from the repo's root" '[docs.words]' '"./a.md" = 3'
rm "$R/docs/cadence.toml"; mkdir -p "$TMP/reg"; printf '[docs]\nskip = []\n' > "$TMP/reg/cadence.toml"
out=$(python3 "$DC/files/scripts/cadence_config.py" --repo "$R" --check 2>&1); rc=$?
[ "$rc" = 1 ] && says "[docs] is the repo's decision" && ok "9j and a [docs] in the machine's file" || bad "9j"

echo; echo "$PASS passed, $FAIL failed"; [ "$FAIL" -eq 0 ]
