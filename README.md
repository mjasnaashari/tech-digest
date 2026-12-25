# Tech Digest Generator

A zero-dependency shell script that fetches recent posts from public Telegram channels (`t.me/s/`) and bundles them into a clean, source-verified prompt ready to paste or upload into **Gemini** or **Claude** (with Web Search enabled).

## Requirements
- `bash`, `curl`, `python3` (standard library only — no `pip` installs needed)
- Optional: `wl-copy`, `xclip`, `xsel`, or `pbcopy` for automatic clipboard copy

## Quick Start
```bash
chmod +x tech_digest.sh
./tech_digest.sh
```
This generates `tech_digest_prompt.txt` (and copies it to your clipboard if supported). Paste or upload it into Gemini or Claude and send.

## Global CLI
```bash
sudo ln -sf "$(pwd)/tech_digest.sh" /usr/local/bin/tech-digest
```
Output saves to your current directory (`$PWD`). Set `export DIGEST_OUT="$HOME/tech_digest_prompt.txt"` in `~/.zshrc` or `~/.bashrc` for one central file, or use `-o <path>`.

## Common Options
| Flag | Default | Description |
| :--- | :--- | :--- |
| `-d, --days <N>` | `7` | Lookback window in days |
| `--from` / `--to <YYYY-MM-DD>` | — | Custom date range (overrides `--days`) |
| `-m, --max-items <N>` | `20` | Max news items in the final digest |
| `--detail <level>` | `brief` | `brief` (1 line), `short` (1–2 sentences), `detailed` (2–3 sentences) |
| `-l, --lang <lang>` | `English` | Output language (e.g. `English`, `Persian`) |
| `-t, --timezone <TZ>` | `UTC` | Timezone for date calculations (e.g. `Asia/Tehran`) |
| `-c, --channels <list>` | *(from script)* | Comma-separated Telegram URLs or handles |
| `--no-telegram` | off | Web-search-only prompt (skips Telegram) |
| `--delay <sec>` | `2.5` | Pause between Telegram requests to avoid rate limits |
| `-o, --output <file>` | `tech_digest_prompt.txt` | Output file path |

Run `./tech_digest.sh --help` for all flags.

## Examples
```bash
# Fetch all posts in the window (heavy input, still brief 20-item output)
tech-digest --max-pages 10 --max-posts 999999 --max-chars 999999

# Last 3 days, max 15 items, slightly more detail
./tech_digest.sh -d 3 -m 15 --detail short

# Exact date range in Tehran time, Persian output
./tech_digest.sh --from 2026-12-18 --to 2026-12-25 -t Asia/Tehran -l Persian

# Web-only (no Telegram)
./tech_digest.sh --no-telegram
```

## Customizing Sources
Edit the `configure_sources()` function at the top of `tech_digest.sh` to add or remove:
- `TELEGRAM_CHANNELS` (supports `https://t.me/name`, `@name`, or `name`)
- `TECH_NEWS_SOURCES`, `RESEARCH_SECURITY_SOURCES`, `RELEASE_SOURCES`, and `BROAD_DISCOVERY_TOPICS`

## Troubleshooting
- **`[WARN]` on a Telegram channel:** The channel may be private, renamed, or temporarily rate-limited. Verify by opening `https://t.me/s/<channel>` in a browser, or increase `--delay`.
- **Proxy support:** Uses `curl`, so standard `HTTP_PROXY` / `HTTPS_PROXY` / `ALL_PROXY` environment variables work automatically.
