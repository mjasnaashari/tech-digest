---
name: tech-digest
description: Run local tech-digest CLI, verify primary sources via web search, and output a concise tech digest.
---

1. Run `tech-digest -o /tmp/tech_digest_prompt.txt --no-clip` (map user requests to flags: `-d`, `--from`/`--to`, `-m`, `-l`, `-t`, `--detail`, `--no-telegram`, `--no-trending`; run `tech-digest --help` only if unsure about a flag). Do not print the raw file.
2. Read `/tmp/tech_digest_prompt.txt` and follow all rules inside it strictly.
3. Verify leads and web sources with your available web search/fetch tools (batch queries). Never cite `t.me` in `Source:`.
4. Reply with only the final digest.
