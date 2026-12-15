#!/usr/bin/env python3
"""Generate ICS files for Australian school holidays from scraped data.

Reads scripts/school_holidays/data.json and writes one .ics file per state
into Resources/SchoolHolidays/. Each VEVENT covers one break:
DTSTART = first day, DTEND = last day + 1 (exclusive end per RFC 5545), stable
UIDs, and attribution in X-WR-CALDESC / DESCRIPTION.

The output is deterministic for a given data.json (DTSTAMP comes from the
dataset's generated date), so re-running produces an identical diff.

Usage: python3 generate_ics.py [--data data.json] [--out-dir ../../Resources/SchoolHolidays]
"""
import argparse
import json
from datetime import date, timedelta
from pathlib import Path

SOURCE_URL = "https://www.simplecalendar.com.au/school-term-dates/"
ATTRIBUTION = (
    "School term dates from simplecalendar.com.au (" + SOURCE_URL + "), "
    "based on state education department publications. Reused under "
    "simplecalendar.com.au terms of use (personal and commercial). "
    "Not an official government publication."
)
CALDESC = (
    "School term dates from simplecalendar.com.au; reused per their terms; "
    "not an official government publication."
)


def esc(text: str) -> str:
    """Escape an iCalendar TEXT value (backslash, comma, semicolon, newline)."""
    return (
        text.replace("\\", "\\\\")
        .replace(";", "\\;")
        .replace(",", "\\,")
        .replace("\n", "\\n")
    )


def make_uid(state: str, name: str, start: str) -> str:
    slug = name.lower().replace(" ", "-")
    return f"school-holiday-{state}-{start}-{slug}@menubar-calendar.local"


def year_label(name: str, start: date, end: date) -> str:
    """School-year label used in SUMMARY.

    Summer breaks straddle two calendar years: label them '2026–27', matching
    the site. Autumn/Winter/Spring breaks live inside one year: '2027'.
    """
    if name.startswith("Summer") and start.year != end.year:
        return f"{start.year}\u2013{str(end.year)[-2:]}"
    return str(start.year)


def generate_ics_for_state(state: str, breaks: list, dtstamp: str) -> str:
    lines = [
        "BEGIN:VCALENDAR",
        "VERSION:2.0",
        "PRODID:-//MenubarCalendar//Australian School Holidays//EN",
        f"X-WR-CALNAME:{state.upper()} School Holidays",
        f"X-WR-CALDESC:{esc(CALDESC)}",
        "CALSCALE:GREGORIAN",
        "METHOD:PUBLISH",
    ]

    for b in breaks:
        name = b["name"]
        start = date.fromisoformat(b["start"])
        end_inclusive = date.fromisoformat(b["end"])
        end_exclusive = end_inclusive + timedelta(days=1)
        label = year_label(name, start, end_inclusive)
        summary = f"{state.upper()} {name} ({label})"
        uid = make_uid(state, name, b["start"])

        lines.extend([
            "BEGIN:VEVENT",
            f"UID:{uid}",
            f"DTSTAMP:{dtstamp}",
            f"DTSTART;VALUE=DATE:{start.strftime('%Y%m%d')}",
            f"DTEND;VALUE=DATE:{end_exclusive.strftime('%Y%m%d')}",
            f"SUMMARY:{esc(summary)}",
            "CATEGORIES:SCHOOL_HOLIDAYS",
            f"DESCRIPTION:{esc(ATTRIBUTION)}",
            "TRANSP:TRANSPARENT",
            "END:VEVENT",
        ])

    lines.append("END:VCALENDAR")
    return "\r\n".join(lines) + "\r\n"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default="data.json", help="Path to scraped data JSON")
    ap.add_argument("--out-dir", default="../../Resources/SchoolHolidays",
                    help="Output directory for .ics files")
    args = ap.parse_args()

    with open(args.data, encoding="utf-8") as f:
        dataset = json.load(f)

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    # DTSTAMP derived from the dataset date so regeneration is stable.
    dtstamp = dataset["generated_utc"].replace("-", "") + "T000000Z"
    gaps = dataset.get("gaps", [])

    for state, breaks in sorted(dataset["states"].items()):
        ics_content = generate_ics_for_state(state, breaks, dtstamp)
        out_path = out_dir / f"{state}.ics"
        with open(out_path, "w", encoding="utf-8", newline="") as f:
            f.write(ics_content)
        print(f"[{state.upper()}] {len(breaks)} events → {out_path}")

    if gaps:
        print("\nGAPS (not included in ICS):")
        for g in gaps:
            print(f"  - {g}")


if __name__ == "__main__":
    main()
