#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# tech_digest.sh — Dynamic Tech Digest Prompt, Telegram & Trending Generator
# Zero external dependencies (requires only: bash, curl, python3)
# ==============================================================================

# --- Default Parameters (override via CLI flags or environment variables) ---
DAYS="${DIGEST_DAYS:-7}"
FROM_DATE="${DIGEST_FROM:-}"          # Optional explicit start date (YYYY-MM-DD)
TO_DATE="${DIGEST_TO:-}"              # Optional explicit end date (YYYY-MM-DD)
MAX_ITEMS="${DIGEST_MAX_ITEMS:-20}"
TIMEZONE="${DIGEST_TIMEZONE:-UTC}"    # e.g. "UTC" or "Asia/Tehran"
LANGUAGE="${DIGEST_LANGUAGE:-English}"
DETAIL="${DIGEST_DETAIL:-brief}"      # brief | short | detailed
OUT="${DIGEST_OUT:-tech_digest_prompt.txt}"

INCLUDE_TELEGRAM="${DIGEST_TELEGRAM:-1}"      # 1 = fetch Telegram, 0 = skip
CHANNELS_OVERRIDE="${DIGEST_CHANNELS:-}"      # Optional comma-separated links/handles
MAX_PAGES="${DIGEST_MAX_PAGES:-2}"            # Max Telegram pages per channel
MAX_POSTS="${DIGEST_MAX_POSTS:-25}"           # Max posts kept per channel
MAX_CHARS="${DIGEST_MAX_CHARS:-350}"          # Max chars per post (token saver)

INCLUDE_TRENDING="${DIGEST_TRENDING:-1}"      # 1 = fetch GitHub/GitStock trending, 0 = skip
TRENDING_LIMIT="${DIGEST_TRENDING_LIMIT:-25}" # Max repos kept per trending source

DELAY_SEC="${DIGEST_DELAY:-2.5}"              # Pause between requests (anti-429)
COPY_CLIPBOARD="${DIGEST_CLIP:-1}"            # 1 = auto-copy if clipboard tool exists

# ==============================================================================
# Sources Configuration — Edit this function to customize your repo anytime
# ==============================================================================
configure_sources() {
  # Public Telegram channels (accepts full t.me URLs, @handles, or plain handles)
  TELEGRAM_CHANNELS=(
    "https://t.me/Linuxor"
    "https://t.me/TheDeepTech"
    "https://t.me/AI_DeepMind"
    "https://t.me/jadivarlog"
    "https://t.me/CodeJustForFun"
    "https://t.me/devtwitter"
    "https://t.me/openuni4"
    "https://t.me/mrasgh_ai"
  )

  # Trending repository feeds (fetched directly via curl)
  # Supports github.com/trending (?since=daily|weekly|monthly) and gitstock.org (daily|weekly|monthly)
  TRENDING_SOURCES=(
    "https://github.com/trending"
    "https://gitstock.org/zh/trending/weekly"
  )

  # Tech & systems news (live web search)
  TECH_NEWS_SOURCES=(
    "Hacker News"
    "Lobsters (lobste.rs)"
    "LWN (lwn.net)"
    "Ars Technica (Tech Lab / IT)"
    "Phoronix (phoronix.com)"
  )

  # Research & security (live web search)
  RESEARCH_SECURITY_SOURCES=(
    "IACR ePrint (eprint.iacr.org)"
    "arXiv cs.CR"
    "CISA KEV alerts"
    "critical CVEs"
    "supply-chain incidents"
  )

  # Software releases (reported only if released inside TIME_WINDOW)
  RELEASE_SOURCES=(
    "Linux Kernel"
    "PHP"
    "Laravel"
    "nginx"
    "Caddy"
    "Node.js"
    "PostgreSQL"
    "Redis"
    "Godot Engine"
    "Unreal Engine"
  )

  # Broad topic-agnostic discovery areas
  BROAD_DISCOVERY_TOPICS=(
    "major stable releases"
    "architecture rewrites"
    "hardware and AI milestones"
    "breaking changes and deprecations"
    "major technical controversies and debunks"
  )

  # Platforms to exclude from discovery
  EXCLUDED_PLATFORMS=(
    "Instagram"
  )
}

# ==============================================================================
# Helpers
# ==============================================================================
usage() {
  cat <<EOF
Usage: $(basename "$0") [OPTIONS] [DAYS]

Generate a dynamic tech-digest prompt bundled with fresh public Telegram leads
and trending GitHub/GitStock repositories, ready for Gemini or Claude.

Options:
  -d, --days <N>             Lookback window in days (default: ${DAYS})
      --from <YYYY-MM-DD>    Explicit start date (overrides --days)
      --to <YYYY-MM-DD>      Explicit end date (used with --from; default: today)
  -m, --max-items <N>        Maximum news items in digest (default: ${MAX_ITEMS})
  -l, --lang <LANGUAGE>      Output language (default: ${LANGUAGE})
  -t, --timezone <TZ>        IANA timezone, e.g. UTC, Asia/Tehran (default: ${TIMEZONE})
      --detail <LEVEL>       Summary length: brief | short | detailed (default: ${DETAIL})
  -o, --output <FILE>        Output file path (default: ${OUT})
  -c, --channels <LIST>      Override Telegram channels (comma-separated URLs or handles)
      --no-telegram          Skip Telegram fetching
      --no-trending          Skip GitHub / GitStock trending fetching
      --trending-limit <N>   Max repos kept per trending source (default: ${TRENDING_LIMIT})
      --max-pages <N>        Max Telegram pages per channel (default: ${MAX_PAGES})
      --max-posts <N>        Max posts kept per channel (default: ${MAX_POSTS})
      --max-chars <N>        Max characters per Telegram post (default: ${MAX_CHARS})
      --delay <SEC>          Delay in seconds between requests (default: ${DELAY_SEC})
      --no-clip              Do not copy generated prompt to clipboard
  -h, --help                 Show this help message

Examples:
  $(basename "$0")
  $(basename "$0") -d 3 -m 15 --detail short
  $(basename "$0") --from 2026-12-18 --to 2026-12-25 -t Asia/Tehran -l Persian
  $(basename "$0") --max-pages 10 --max-posts 999999 --max-chars 999999
EOF
}

require_arg() {
  if [[ $# -lt 2 || -z "$2" ]]; then
    echo "Error: option '$1' requires a value." >&2
    exit 1
  fi
}

require_pos_int() {
  local name="$1" val="$2"
  if ! [[ "$val" =~ ^[1-9][0-9]*$ ]]; then
    echo "Error: ${name} must be a positive integer (got '${val}')." >&2
    exit 1
  fi
}

join_by() {
  local sep="$1"
  shift
  local out="" item
  for item in "$@"; do
    if [[ -n "$out" ]]; then
      out+="${sep}${item}"
    else
      out="$item"
    fi
  done
  printf '%s' "$out"
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -d|--days)
        require_arg "$1" "${2:-}"; DAYS="$2"; shift 2 ;;
      --from)
        require_arg "$1" "${2:-}"; FROM_DATE="$2"; shift 2 ;;
      --to)
        require_arg "$1" "${2:-}"; TO_DATE="$2"; shift 2 ;;
      -m|--max-items)
        require_arg "$1" "${2:-}"; MAX_ITEMS="$2"; shift 2 ;;
      -l|--lang|--language)
        require_arg "$1" "${2:-}"; LANGUAGE="$2"; shift 2 ;;
      -t|--timezone)
        require_arg "$1" "${2:-}"; TIMEZONE="$2"; shift 2 ;;
      --detail)
        require_arg "$1" "${2:-}"; DETAIL="$2"; shift 2 ;;
      -o|--output)
        require_arg "$1" "${2:-}"; OUT="$2"; shift 2 ;;
      -c|--channels)
        require_arg "$1" "${2:-}"; CHANNELS_OVERRIDE="$2"; shift 2 ;;
      --no-telegram)
        INCLUDE_TELEGRAM=0; shift ;;
      --no-trending)
        INCLUDE_TRENDING=0; shift ;;
      --trending-limit)
        require_arg "$1" "${2:-}"; TRENDING_LIMIT="$2"; shift 2 ;;
      --max-pages)
        require_arg "$1" "${2:-}"; MAX_PAGES="$2"; shift 2 ;;
      --max-posts)
        require_arg "$1" "${2:-}"; MAX_POSTS="$2"; shift 2 ;;
      --max-chars)
        require_arg "$1" "${2:-}"; MAX_CHARS="$2"; shift 2 ;;
      --delay)
        require_arg "$1" "${2:-}"; DELAY_SEC="$2"; shift 2 ;;
      --no-clip)
        COPY_CLIPBOARD=0; shift ;;
      -h|--help)
        usage; exit 0 ;;
      *)
        if [[ "$1" =~ ^[0-9]+$ ]]; then
          DAYS="$1"; shift
        else
          echo "Error: unknown argument '$1'. Run '$0 --help' for usage." >&2
          exit 1
        fi
        ;;
    esac
  done

  require_pos_int "--days" "$DAYS"
  require_pos_int "--max-items" "$MAX_ITEMS"
  require_pos_int "--trending-limit" "$TRENDING_LIMIT"
  require_pos_int "--max-pages" "$MAX_PAGES"
  require_pos_int "--max-posts" "$MAX_POSTS"
  require_pos_int "--max-chars" "$MAX_CHARS"

  if ! [[ "$DELAY_SEC" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
    echo "Error: --delay must be a non-negative number (got '${DELAY_SEC}')." >&2
    exit 1
  fi

  case "$DETAIL" in
    brief|short|detailed) ;;
    *)
      echo "Error: --detail must be one of: brief, short, detailed (got '${DETAIL}')." >&2
      exit 1 ;;
  esac

  if [[ -n "$TO_DATE" && -z "$FROM_DATE" ]]; then
    echo "Error: --to requires --from." >&2
    exit 1
  fi

  if [[ -n "$CHANNELS_OVERRIDE" ]]; then
    TELEGRAM_CHANNELS=()
    local raw_channels ch
    IFS=',' read -r -a raw_channels <<< "$CHANNELS_OVERRIDE"
    for ch in "${raw_channels[@]}"; do
      ch="${ch// /}"
      if [[ -n "$ch" ]]; then
        TELEGRAM_CHANNELS+=("$ch")
      fi
    done
  fi
}

compute_window() {
  local win
  win="$(python3 - "$DAYS" "$TIMEZONE" "$FROM_DATE" "$TO_DATE" <<'PY'
import sys
from datetime import datetime, timedelta, timezone

days = int(sys.argv[1])
tz_name = sys.argv[2]
from_arg = sys.argv[3]
to_arg = sys.argv[4]

try:
    from zoneinfo import ZoneInfo
    tz = ZoneInfo(tz_name)
except Exception:
    print(f"[WARN] Unknown timezone '{tz_name}', falling back to UTC.", file=sys.stderr)
    tz = timezone.utc

now = datetime.now(tz)

if from_arg:
    try:
        since_dt = datetime.strptime(from_arg, "%Y-%m-%d").replace(tzinfo=tz)
    except ValueError:
        print(f"Error: invalid --from date '{from_arg}' (expected YYYY-MM-DD).", file=sys.stderr)
        sys.exit(1)
    if to_arg:
        try:
            until_dt = datetime.strptime(to_arg, "%Y-%m-%d").replace(hour=23, minute=59, second=59, tzinfo=tz)
        except ValueError:
            print(f"Error: invalid --to date '{to_arg}' (expected YYYY-MM-DD).", file=sys.stderr)
            sys.exit(1)
    else:
        until_dt = now
    if since_dt > until_dt:
        print("Error: --from date must be earlier than or equal to --to date.", file=sys.stderr)
        sys.exit(1)
    desc = "custom range"
else:
    until_dt = now
    since_dt = now - timedelta(days=days)
    desc = f"last {days} days"

print(
    since_dt.strftime("%Y-%m-%d"),
    until_dt.strftime("%Y-%m-%d"),
    since_dt.astimezone(timezone.utc).isoformat(),
    until_dt.astimezone(timezone.utc).isoformat(),
    desc,
    sep="|",
)
PY
)"
  IFS='|' read -r SINCE_DATE UNTIL_DATE SINCE_ISO UNTIL_ISO WINDOW_DESC <<< "$win"
}

build_prompt() {
  local use_tg=0 use_tr=0
  if [[ "$INCLUDE_TELEGRAM" -eq 1 && ${#TELEGRAM_CHANNELS[@]} -gt 0 ]]; then
    use_tg=1
  fi
  if [[ "$INCLUDE_TRENDING" -eq 1 && ${#TRENDING_SOURCES[@]} -gt 0 ]]; then
    use_tr=1
  fi

  local attached_blocks=()
  if [[ "$use_tg" -eq 1 ]]; then
    attached_blocks+=('`<telegram_leads>`')
  fi
  if [[ "$use_tr" -eq 1 ]]; then
    attached_blocks+=('`<trending_leads>`')
  fi

  local detail_rule bullet_placeholder
  case "$DETAIL" in
    brief)
      detail_rule="One compact line per item (max 15 words for summary + impact)."
      bullet_placeholder="<Ultra-brief what changed + engineering impact, max 15 words.>"
      ;;
    short)
      detail_rule="1-2 short factual sentences per item (what changed + concrete engineering impact)."
      bullet_placeholder="<1-2 short factual sentences covering what changed and why it matters.>"
      ;;
    detailed)
      detail_rule="2-3 concise technical sentences per item (what changed, key numbers/specs, and engineering impact)."
      bullet_placeholder="<2-3 concise technical sentences covering specifics and engineering impact.>"
      ;;
  esac

  {
    printf '# Dynamic Tech Digest\n\n'
    printf '## Run Parameters\n'
    printf -- '- TIME_WINDOW: %s to %s (%s)\n' "$SINCE_DATE" "$UNTIL_DATE" "$WINDOW_DESC"
    printf -- '- TIMEZONE: %s\n' "$TIMEZONE"
    printf -- '- MAX_ITEMS: %s\n' "$MAX_ITEMS"
    printf -- '- LANGUAGE: %s\n' "$LANGUAGE"
    printf -- '- DETAIL_LEVEL: %s\n\n' "$DETAIL"

    printf '## Core Rules\n'
    if [[ ${#attached_blocks[@]} -gt 0 ]]; then
      printf 'Act as a technical news researcher using live web search PLUS the attached %s data below. Print the exact `Window:` on line 1. Never invent events, dates, metrics, or URLs—only cite exact URLs returned by your search results or verified from the attached leads. Keep output focused: no intro, no filler, and **no "Failed Sources" section** (skip quiet or unindexed sources silently).\n\n' "$(join_by " and " "${attached_blocks[@]}")"
    else
      printf 'Act as a technical news researcher using live web search. Print the exact `Window:` on line 1. Never invent events, dates, metrics, or URLs—only cite exact URLs returned by your search results in this run. Keep output focused: no intro, no filler, and **no "Failed Sources" section** (skip quiet or unindexed sources silently).\n\n'
    fi

    printf '## Sources to Cover (Strictly Within `TIME_WINDOW`)\n'
    local idx=1

    if [[ "$use_tg" -eq 1 ]]; then
      printf '%d. **Attached Telegram Leads (`<telegram_leads>` below):** Read all provided posts (including non-English/Persian posts) and summarize relevant technical items in `LANGUAGE`. **Hard rule:** treat Telegram posts as discovery leads only—use their extracted links or live web search to verify and cite the **primary technical source**, or drop the item. Never put a `t.me` link in `Source:`.\n' "$idx"
      idx=$((idx + 1))
    fi

    if [[ "$use_tr" -eq 1 ]]; then
      printf '%d. **Attached Trending Repositories (`<trending_leads>` below):** Review the GitHub & GitStock trending repos. Highlight only genuinely high-signal engineering tools, frameworks, or major releases (skip empty wrappers, awesome-lists, and hype repos) and cite their direct `https://github.com/owner/repo` URL in `Source:`.\n' "$idx"
      idx=$((idx + 1))
    fi

    if [[ ${#TECH_NEWS_SOURCES[@]} -gt 0 ]]; then
      printf '%d. **Tech & Systems News (live search):** %s.\n' "$idx" "$(join_by ", " "${TECH_NEWS_SOURCES[@]}")"
      idx=$((idx + 1))
    fi

    if [[ ${#RESEARCH_SECURITY_SOURCES[@]} -gt 0 ]]; then
      printf '%d. **Research & Security (live search):** %s.\n' "$idx" "$(join_by ", " "${RESEARCH_SECURITY_SOURCES[@]}")"
      idx=$((idx + 1))
    fi

    if [[ ${#RELEASE_SOURCES[@]} -gt 0 ]]; then
      printf '%d. **Software Releases (live search, only if released in window):** %s.\n' "$idx" "$(join_by ", " "${RELEASE_SOURCES[@]}")"
      idx=$((idx + 1))
    fi

    if [[ ${#BROAD_DISCOVERY_TOPICS[@]} -gt 0 ]]; then
      local excl_note=""
      if [[ ${#EXCLUDED_PLATFORMS[@]} -gt 0 ]]; then
        excl_note=" Do not search $(join_by ", " "${EXCLUDED_PLATFORMS[@]}")."
      fi
      printf '%d. **Broad Discovery (live search):** %s.%s\n' "$idx" "$(join_by ", " "${BROAD_DISCOVERY_TOPICS[@]}")" "$excl_note"
    fi

    cat <<'EOF'

## Filtering & Verification
- **Strict window:** Only items published or updated within `TIME_WINDOW`. Never pad with older news.
- **Deduplicate & rank:** Merge overlapping stories across all sources. Rank by `Impact x Breadth` (technical magnitude x affected developers/systems).
- **Hard drops:** Clickbait, rumors, PR fluff without technical substance, funding/M&A news, hiring posts, opinion essays without new facts, ads, memes, and listicles.
- **Primary sources only:** Every `Source:` must be a plain, direct primary URL (`https://...`)—official release note, tag/commit, repository, CVE/advisory, paper, spec, or first-party engineering post. Never cite aggregators, news rewrites, Telegram/X/LinkedIn, or redirect links.
- **Anti-hype check:** Claims of >5x speedups/gains, broken widely-trusted crypto/tech, consensus-breaking results, or single non-primary claims require the primary document plus **at least 2 independent credible confirmations**. Otherwise label `Unverified` or `Debunked` (with a short reason) or move it to `Skipped as hype`.

## Output Format
EOF
    printf 'Respond in `LANGUAGE`. Pick at most `MAX_ITEMS` items under 3-6 dynamic category headings. %s\n\n' "$detail_rule"
    printf '**Window:** `%s` to `%s` (`%s`)\n\n' "$SINCE_DATE" "$UNTIL_DATE" "$TIMEZONE"
    printf '### [Dynamic Category]\n'
    printf -- '- **[Factual Headline]** (`YYYY-MM-DD` | `Confirmed` / `Unverified: <short reason>` / `Debunked: <short reason>`) — %s | Source: https://exact-plain-primary-url\n\n' "$bullet_placeholder"
    cat <<'EOF'
### Skipped as hype
- **<Claim>** — <1-line technical reason.> (or `None this window.`)
EOF
  } > "$OUT"
}

fetch_telegram_leads() {
  python3 - "$SINCE_ISO" "$UNTIL_ISO" "$MAX_PAGES" "$MAX_POSTS" "$MAX_CHARS" "$DELAY_SEC" "${TELEGRAM_CHANNELS[@]}" <<'PY'
import re
import subprocess
import sys
import time
from datetime import datetime, timezone
from html.parser import HTMLParser

since_dt = datetime.fromisoformat(sys.argv[1]).astimezone(timezone.utc)
until_dt = datetime.fromisoformat(sys.argv[2]).astimezone(timezone.utc)
max_pages = int(sys.argv[3])
max_posts = int(sys.argv[4])
max_chars = int(sys.argv[5])
delay_sec = float(sys.argv[6])
channels = sys.argv[7:]

UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
SKIP_URL = re.compile(r"^https?://(t\.me|telegram\.me|telegram\.org|cdn-telegram\.org|telesco\.pe)/", re.I)


class MsgParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.in_text = False
        self.depth = 0
        self.parts = []
        self.links = []

    def handle_starttag(self, tag, attrs):
        attr = dict(attrs)
        classes = attr.get("class", "").split()
        if not self.in_text and tag == "div" and "tgme_widget_message_text" in classes and "js-message_reply_text" not in classes:
            self.in_text = True
            self.depth = 1
            return
        if tag == "a":
            href = attr.get("href", "")
            if href.startswith(("http://", "https://")) and not SKIP_URL.match(href):
                if self.in_text or "tgme_widget_message_link_preview" in classes:
                    self.links.append(href)
        if self.in_text:
            if tag == "div":
                self.depth += 1
            elif tag == "br":
                self.parts.append(" ")

    def handle_endtag(self, tag):
        if self.in_text and tag == "div":
            self.depth -= 1
            if self.depth == 0:
                self.in_text = False

    def handle_data(self, data):
        if self.in_text:
            self.parts.append(data)


req_count = 0


def fetch_html(url):
    global req_count
    last_err = "unknown error"
    for attempt in range(3):
        if req_count > 0:
            time.sleep(delay_sec if attempt == 0 else delay_sec * (attempt + 1))
        req_count += 1

        res = subprocess.run(
            [
                "curl", "-sSL",
                "--connect-timeout", "10",
                "--max-time", "25",
                "-A", UA,
                "-w", "\n__HTTP_CODE__:%{http_code}",
                url,
            ],
            capture_output=True,
            text=True,
        )
        if res.returncode != 0:
            err_line = res.stderr.strip().splitlines()[-1] if res.stderr.strip() else "network error"
            last_err = f"curl exit {res.returncode} ({err_line})"
            continue

        body, sep, code_str = res.stdout.rpartition("\n__HTTP_CODE__:")
        code = int(code_str.strip()) if sep and code_str.strip().isdigit() else 0
        if code == 200:
            return body, None
        last_err = f"HTTP {code}"
        if code in (429, 500, 502, 503, 504):
            continue
        break
    return "", last_err


total_posts = 0
seen_channels = set()

for raw_ch in channels:
    ch = re.sub(r"^https?://(?:t\.me|telegram\.me)/(?:s/)?", "", raw_ch.strip(), flags=re.I)
    ch = ch.lstrip("@").split("?")[0].strip("/")
    if not ch or ch.lower() in seen_channels:
        continue
    seen_channels.add(ch.lower())

    posts = {}
    before_id = None
    fetched_any = False
    fail_reason = None

    for page in range(max_pages):
        url = f"https://t.me/s/{ch}" if before_id is None else f"https://t.me/s/{ch}?before={before_id}"
        html, err = fetch_html(url)
        if err:
            fail_reason = err
            break
        if "tgme_widget_message" not in html:
            if page == 0:
                fail_reason = "HTTP 200 but no public web preview (private, renamed, or blocked)"
            break

        fetched_any = True
        chunks = html.split('<div class="tgme_widget_message_wrap')[1:]
        if not chunks:
            break

        page_min_id = None
        page_oldest_dt = None

        for chunk in chunks:
            m_id = re.search(r'data-post="[^/]+/(\d+)"', chunk)
            m_dt = (
                re.search(r'tgme_widget_message_date[^>]*>.*?<time[^>]+datetime="([^"]+)"', chunk, re.S)
                or re.search(r'<time[^>]+datetime="([^"]+)"', chunk)
            )
            if not m_id or not m_dt:
                continue

            pid = int(m_id.group(1))
            try:
                dt = datetime.fromisoformat(m_dt.group(1).replace("Z", "+00:00")).astimezone(timezone.utc)
            except ValueError:
                continue

            if page_min_id is None or pid < page_min_id:
                page_min_id = pid
            if page_oldest_dt is None or dt < page_oldest_dt:
                page_oldest_dt = dt

            if dt < since_dt or dt > until_dt or pid in posts:
                continue

            parser = MsgParser()
            parser.feed(chunk)
            text = re.sub(r"\s+", " ", "".join(parser.parts)).strip()
            links = list(dict.fromkeys(parser.links))
            if not text and not links:
                continue
            if len(text) > max_chars:
                text = text[:max_chars].rstrip() + "…"
            posts[pid] = (dt.strftime("%Y-%m-%d"), text, links)

        if (
            page_min_id is None
            or page_min_id == before_id
            or (page_oldest_dt and page_oldest_dt < since_dt)
            or len(posts) >= max_posts
        ):
            break
        before_id = page_min_id

    if not fetched_any:
        print(f"[WARN] @{ch}: {fail_reason}", file=sys.stderr)
        continue

    kept = sorted(posts.keys(), reverse=True)[:max_posts]
    print(f"[OK] @{ch}: {len(kept)} posts in window", file=sys.stderr)
    if kept:
        total_posts += len(kept)
        print(f"### @{ch}")
        for pid in kept:
            d, text, links = posts[pid]
            link_part = f" | Links: {', '.join(links[:3])}" if links else ""
            print(f"- [{d}] {text}{link_part}")
        print()

if total_posts == 0:
    print("(No Telegram posts collected in this window.)")
PY
}

fetch_trending_leads() {
  python3 - "$TRENDING_LIMIT" "$DELAY_SEC" "${TRENDING_SOURCES[@]}" <<'PY'
import html as html_lib
import json
import re
import subprocess
import sys
import time
from urllib.parse import urlparse

limit = int(sys.argv[1])
delay_sec = float(sys.argv[2])
sources = sys.argv[3:]

UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
req_count = 0


def fetch_url(url):
    global req_count
    last_err = "unknown error"
    for attempt in range(3):
        if req_count > 0:
            time.sleep(delay_sec if attempt == 0 else delay_sec * (attempt + 1))
        req_count += 1

        res = subprocess.run(
            [
                "curl", "-sSL",
                "--connect-timeout", "10",
                "--max-time", "25",
                "-A", UA,
                "-w", "\n__HTTP_CODE__:%{http_code}",
                url,
            ],
            capture_output=True,
            text=True,
        )
        if res.returncode != 0:
            err_line = res.stderr.strip().splitlines()[-1] if res.stderr.strip() else "network error"
            last_err = f"curl exit {res.returncode} ({err_line})"
            continue

        body, sep, code_str = res.stdout.rpartition("\n__HTTP_CODE__:")
        code = int(code_str.strip()) if sep and code_str.strip().isdigit() else 0
        if code == 200:
            return body, None
        last_err = f"HTTP {code}"
        if code in (429, 500, 502, 503, 504):
            continue
        break
    return "", last_err


def clean_html_text(raw):
    text = re.sub(r"<[^>]+>", " ", raw)
    return re.sub(r"\s+", " ", html_lib.unescape(text)).strip()


def parse_github_trending(raw_html):
    items = []
    articles = re.findall(r'<article[^>]*class="[^"]*Box-row[^"]*"[^>]*>(.*?)</article>', raw_html, re.S)
    for art in articles:
        m_repo = re.search(r'<h2[^>]*>.*?<a[^>]+href="/([^/"?#]+/[^/"?#]+)"', art, re.S)
        if not m_repo:
            continue
        full_name = m_repo.group(1).strip()

        m_desc = re.search(r"<p[^>]*>(.*?)</p>", art, re.S)
        desc = clean_html_text(m_desc.group(1)) if m_desc else ""

        m_lang = re.search(r'itemprop="programmingLanguage"[^>]*>(.*?)</span>', art, re.S)
        lang = clean_html_text(m_lang.group(1)) if m_lang else ""

        m_stars = re.search(r'href="/[^"]+/stargazers"[^>]*>(.*?)</a>', art, re.S)
        stars = clean_html_text(m_stars.group(1)) if m_stars else ""

        plain = clean_html_text(art)
        m_gain = re.search(r"([\d,]+\s+stars\s+(?:today|this week|this month))", plain, re.I)
        gained = m_gain.group(1) if m_gain else ""

        items.append({
            "full_name": full_name,
            "url": f"https://github.com/{full_name}",
            "desc": desc,
            "lang": lang,
            "stars": stars,
            "gained": gained,
        })
    return items


def parse_gitstock(raw_json, period):
    try:
        data = json.loads(raw_json)
    except json.JSONDecodeError:
        return [], ""

    snap_date = data.get("date", "")
    raw_items = data.get("items") or (data.get("data") or {}).get("items") or []
    period_label = {"daily": "today", "weekly": "this week", "monthly": "this month"}.get(period, period)

    items = []
    for it in raw_items:
        owner = (it.get("owner") or "").strip()
        repo = (it.get("repo") or "").strip()
        if not owner or not repo:
            continue
        full_name = f"{owner}/{repo}"
        url = (it.get("github_url") or f"https://github.com/{full_name}").strip()
        desc = re.sub(r"\s+", " ", (it.get("description") or "")).strip()
        lang = (it.get("language") or "").strip()
        stars_val = it.get("stars")
        gained_val = it.get("stars_gained")
        stars = f"{stars_val:,}" if isinstance(stars_val, int) else str(stars_val or "")
        gained = f"+{gained_val:,} stars {period_label}" if isinstance(gained_val, int) else ""

        items.append({
            "full_name": full_name,
            "url": url,
            "desc": desc,
            "lang": lang,
            "stars": stars,
            "gained": gained,
        })
    return items, snap_date


seen_repos = set()
total_repos = 0

for raw_url in sources:
    src = raw_url.strip()
    if not src:
        continue
    parsed = urlparse(src)
    host = (parsed.netloc or "").lower()

    if "gitstock.org" in host:
        lower_src = src.lower()
        if "monthly" in lower_src:
            period = "monthly"
        elif "weekly" in lower_src:
            period = "weekly"
        else:
            period = "daily"
        api_url = f"https://gitstock.org/api/v1/github/trending?period={period}"
        body, err = fetch_url(api_url)
        if err:
            print(f"[WARN] gitstock.org ({period}): {err}", file=sys.stderr)
            continue
        items, snap_date = parse_gitstock(body, period)
        label = f"GitStock ({period}" + (f", {snap_date}" if snap_date else "") + ")"
    elif "github.com" in host:
        body, err = fetch_url(src)
        if err:
            print(f"[WARN] {src}: {err}", file=sys.stderr)
            continue
        items = parse_github_trending(body)
        label = f"GitHub Trending ({src})"
    else:
        print(f"[WARN] Unsupported trending source '{src}' (expected github.com or gitstock.org)", file=sys.stderr)
        continue

    kept = []
    for it in items:
        key = it["full_name"].lower()
        if key in seen_repos:
            continue
        seen_repos.add(key)
        kept.append(it)
        if len(kept) >= limit:
            break

    print(f"[OK] {label}: {len(kept)} unique repos", file=sys.stderr)
    if kept:
        total_repos += len(kept)
        print(f"### {label}")
        for it in kept:
            meta = []
            if it["lang"]:
                meta.append(it["lang"])
            if it["stars"]:
                meta.append(f"★ {it['stars']}")
            if it["gained"]:
                meta.append(it["gained"])
            meta_str = f" ({', '.join(meta)})" if meta else ""
            desc_str = f" — {it['desc']}" if it["desc"] else ""
            print(f"- {it['full_name']}{meta_str}{desc_str} | {it['url']}")
        print()

if total_repos == 0:
    print("(No trending repositories collected.)")
PY
}

copy_to_clipboard() {
  local size
  size="$(wc -c < "$OUT")"
  echo "Saved: ${OUT} (${size} bytes)"

  if [[ "$COPY_CLIPBOARD" -eq 0 ]]; then
    echo "Paste or upload ${OUT} into Gemini or Claude."
    return
  fi

  if command -v wl-copy >/dev/null 2>&1 && wl-copy < "$OUT" 2>/dev/null; then
    echo "Copied to clipboard (wl-copy)."
  elif command -v xclip >/dev/null 2>&1 && xclip -selection clipboard < "$OUT" 2>/dev/null; then
    echo "Copied to clipboard (xclip)."
  elif command -v xsel >/dev/null 2>&1 && xsel --clipboard --input < "$OUT" 2>/dev/null; then
    echo "Copied to clipboard (xsel)."
  elif command -v pbcopy >/dev/null 2>&1 && pbcopy < "$OUT" 2>/dev/null; then
    echo "Copied to clipboard (pbcopy)."
  else
    echo "Paste or upload ${OUT} into Gemini or Claude."
  fi
}

main() {
  configure_sources
  parse_args "$@"
  compute_window
  build_prompt

  if [[ "$INCLUDE_TELEGRAM" -eq 1 && ${#TELEGRAM_CHANNELS[@]} -gt 0 ]]; then
    printf '\n---\n<telegram_leads>\n' >> "$OUT"
    fetch_telegram_leads >> "$OUT"
    printf '</telegram_leads>\n' >> "$OUT"
  fi

  if [[ "$INCLUDE_TRENDING" -eq 1 && ${#TRENDING_SOURCES[@]} -gt 0 ]]; then
    printf '\n---\n<trending_leads>\n' >> "$OUT"
    fetch_trending_leads >> "$OUT"
    printf '</trending_leads>\n' >> "$OUT"
  fi

  copy_to_clipboard
}

main "$@"
