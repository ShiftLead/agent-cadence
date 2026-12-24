# Reports of betterleaks 2.0.3

Captured from the real scanner on 2026-12-24, run as `check_secrets.py` runs it over a made repo, and held as it wrote them:
a made-up password in a file (`finding.json`) and in a commit message (`message.json`), a `.p12` file inside a zip
(`p12.json`), a clean commit (`clean.json`), and a commit list it could not read (`incomplete.json`, exit 1).
`betterleaks`, beside them, is the stand-in the tests put on `PATH`: it answers with these, and its head says how.
