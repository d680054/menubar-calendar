#!/usr/bin/env python3
"""Scrape Australian school term dates from simplecalendar.com.au.

Each state/year page server-renders a "Terms and holidays" timeline with one
<li> per break: the break name (Summer 2026–27 / Autumn / Winter / Spring),
its date range ("Fri, 18 Dec 2026 to Tue, 2 Feb 2027" / "Sat, 10 Apr to
Wed, 28 Apr") and the "Back to school" (NSW/VIC/…) or "Next term starts"
(WA/SA/TAS/NT/…) date. The break's last day is the day before that return
date, which also resolves the missing year on ranges like "Sat, 10 Apr to
Wed, 28 Apr".

Note: the Next.js flight payload's `schoolBreaks` array omits the Spring
break, so the rendered timeline is the complete source of truth.

Politeness: serial requests, >=1s apart, <=3 retries with exponential backoff.
Attribution: data (c) simplecalendar.com.au — see generated ICS headers.

Usage: python3 scrape.py [--years 2026 2027 2028] [--out data.json]
"""
import argparse
import html
import json
import re
import sys
import time
import urllib.error
import urllib.request
from datetime import date, timedelta

BASE = "https://www.simplecalendar.com.au/school-term-dates/{state}/{year}"
STATES = ["nsw", "vic", "qld", "sa", "wa", "act", "tas", "nt"]
RETRIES = 3
MIN_INTERVAL = 1.0  # seconds between requests
WINDOW_START = date(2026, 1, 1)
WINDOW_END = date(2028, 12, 31)

MONTHS = {m: i for i, m in enumerate(
    ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"], 1
)}


class PageNotFound(Exception):
    """The state/year page does not exist yet (HTTP 404)."""


def fetch(url: str) -> str:
    last_err = None
    for attempt in range(1, RETRIES + 1):
        try:
            req = urllib.request.Request(url, headers={
                "User-Agent": "MenubarCalendar/1.0 (school-holiday data; contact: local)",
                "Accept": "text/html",
            })
            with urllib.request.urlopen(req, timeout=30) as resp:
                return resp.read().decode("utf-8", errors="replace")
        except urllib.error.HTTPError as e:
            if e.code == 404:
                raise PageNotFound(url) from e
            last_err = e
            wait = 2 ** attempt
            print(f"  retry {attempt}/{RETRIES} after error: {e} (waiting {wait}s)", file=sys.stderr)
            time.sleep(wait)
        except Exception as e:  # noqa: BLE001
            last_err = e
            wait = 2 ** attempt
            print(f"  retry {attempt}/{RETRIES} after error: {e} (waiting {wait}s)", file=sys.stderr)
            time.sleep(wait)
    raise RuntimeError(f"failed to fetch {url}: {last_err}")


def parse_day_month(text: str):
    """Parse 'Sat, 25 Sept' or 'Mon, 11 Oct 2027' -> (day, month, year|None)."""
    m = re.match(r"^([A-Z][a-z]{2}),\s*(\d{1,2})\s+([A-Z][a-z]+)(?:\s+(\d{4}))?$", text.strip())
    if not m:
        return None
    mon = m.group(3)[:3].lower()
    if mon not in MONTHS:
        return None
    year = int(m.group(4)) if m.group(4) else None
    return int(m.group(2)), MONTHS[mon], year


def normalize_name(raw: str) -> str:
    """Map timeline labels to the canonical names used in the ICS feeds."""
    name = raw.strip()
    if name.startswith("Summer"):
        return "Summer Holidays"
    for season in ("Autumn", "Winter", "Spring"):
        if name == season or name.startswith(season + " "):
            return f"{season} Holidays"
    return name


def parse_timeline(raw_html: str, page_year: int):
    """Extract every Holiday <li> from the rendered timeline.

    Returns (breaks, pending): breaks is a list of dicts {name, start, end,
    back_to_school} with ISO dates (`end` is the inclusive last day of the
    break); pending lists breaks whose end date the site has not published yet
    ("Duration: TBC", "Next term starts: Not yet published").
    """
    breaks = []
    pending = []
    for li in re.findall(r"<li\b.*?</li>", raw_html, flags=re.S):
        if ">Holiday</span>" not in li:
            continue
        m_name = re.search(
            r'>Holiday</span><span class="min-w-0 break-words">([^<]+)</span>', li
        )
        ranges = re.findall(
            r'<p class="mt-1 min-w-0 break-words font-mono[^"]*">([^<]+)</p>', li
        )
        m_ret = re.search(
            r"(?:Back to school|Next term starts).*?</span>(.*?)</p>", li, flags=re.S
        )
        if not m_name or not ranges or not m_ret:
            continue
        name_raw = html.unescape(m_name.group(1)).strip()
        range_text = html.unescape(ranges[0]).strip()
        return_text = re.sub(r"<[^>]+>", " ", m_ret.group(1))
        return_text = html.unescape(return_text).strip().lstrip(":：").strip()
        if (
            "Not yet published" in return_text
            or "onwards" in range_text
            or "TBC" in range_text
        ):
            pending.append(f"{name_raw} ({range_text})")
            continue
        parts = re.split(r"\s+to\s+", range_text)
        if len(parts) != 2:
            continue
        start_dm = parse_day_month(parts[0])
        return_dm = parse_day_month(return_text)
        if not start_dm or not return_dm:
            continue
        _, _, return_year = return_dm
        if return_year is None:
            continue
        back_to_school = date(return_year, return_dm[1], return_dm[0])
        end = back_to_school - timedelta(days=1)
        # Infer the start year: same year as the return date unless that would
        # put the start after the end (e.g. Summer breaks starting in December
        # of the previous year).
        start_year = back_to_school.year
        try:
            start = date(start_year, start_dm[1], start_dm[0])
        except ValueError:
            continue
        if start > end:
            start_year -= 1
            try:
                start = date(start_year, start_dm[1], start_dm[0])
            except ValueError:
                continue
        # Sanity check: a break is between 1 and 120 days.
        if start > end or (end - start).days > 120:
            print(
                f"  WARN [{page_year}] implausible range {name_raw}: {start}..{end}",
                file=sys.stderr,
            )
            continue
        breaks.append({
            "name": normalize_name(name_raw),
            "start": start.isoformat(),
            "end": end.isoformat(),
            "back_to_school": back_to_school.isoformat(),
        })
    return breaks, pending


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--years", nargs="+", type=int, default=[2026, 2027, 2028])
    ap.add_argument("--out", default="data.json")
    args = ap.parse_args()

    states_out: dict[str, list] = {}
    gaps: list[str] = []
    pending: list[str] = []
    last_request = 0.0

    for state in STATES:
        merged: dict[tuple, dict] = {}
        for year in args.years:
            url = BASE.format(state=state, year=year)
            elapsed = time.time() - last_request
            if elapsed < MIN_INTERVAL:
                time.sleep(MIN_INTERVAL - elapsed)
            try:
                raw_html = fetch(url)
            except PageNotFound:
                print(f"[{state.upper()} {year}] page not published yet (404)")
                pending.append(f"{state}/{year}: page not published yet (404)")
                last_request = time.time()
                continue
            except RuntimeError as e:
                print(f"[{state.upper()} {year}] FETCH FAILED: {e}", file=sys.stderr)
                gaps.append(f"{state}/{year}: fetch failed")
                last_request = time.time()
                continue
            last_request = time.time()

            breaks, page_pending = parse_timeline(raw_html, year)
            for p in page_pending:
                pending.append(f"{state}/{year}: {p} — end date not yet published")
            if not breaks:
                print(f"[{state.upper()} {year}] no Holiday timeline entries found", file=sys.stderr)
                gaps.append(f"{state}/{year}: no timeline entries")
                continue
            print(f"[{state.upper()} {year}] {len(breaks)} timeline entries: " +
                  ", ".join(f"{b['name']} {b['start']}..{b['end']}" for b in breaks))
            for b in breaks:
                key = (b["name"], b["start"], b["end"])
                merged[key] = b

        # Keep breaks overlapping the 2026–2028 window (includes the summer
        # break that starts in Dec 2025 and the one starting in Dec 2028).
        kept = [
            b for b in merged.values()
            if date.fromisoformat(b["end"]) >= WINDOW_START
            and date.fromisoformat(b["start"]) <= WINDOW_END
        ]
        kept.sort(key=lambda b: b["start"])
        states_out[state] = [
            {"name": b["name"], "start": b["start"], "end": b["end"]} for b in kept
        ]
        print(f"[{state.upper()}] total {len(kept)} unique breaks in 2026–2028")

    with open(args.out, "w", encoding="utf-8") as f:
        json.dump({
            "generated_utc": date.today().isoformat(),
            "source": BASE,
            "notes": (
                "Breaks run from the day after a term ends to the day before the next "
                "term starts (includes weekends and pupil-free days), per simplecalendar.com.au; "
                "NSW uses the Eastern Division calendar."
            ),
            "states": states_out,
            "gaps": gaps,
            "pending": pending,
        }, f, indent=2, ensure_ascii=False)

    print(f"\nWrote {args.out}")
    if pending:
        print("PENDING (not yet published by the site):")
        for p in pending:
            print(f"  - {p}")
    if gaps:
        print("GAPS (unexpected):")
        for g in gaps:
            print(f"  - {g}")
        sys.exit(1)
    print("No unexpected gaps.")


if __name__ == "__main__":
    main()
