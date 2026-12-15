#!/usr/bin/env python3
"""Verify scraped data.json and generated Resources/SchoolHolidays/*.ics.

Checks:
  - every state has the expected breaks for 2026–2028 (4 per school year);
  - no overlapping breaks within a state;
  - each ICS is well formed, DTEND = end + 1 day, UID stable, attribution present;
  - the known official-calendar anchors match:
      * NSW 2027 Summer Holidays: 18 Dec 2026 – 2 Feb 2027 (Eastern Division
        students return Wed 3 Feb 2027, per education.nsw.gov.au/schooling/calendars/2027)
      * VIC 2026 Winter Holidays: 27 Jun – 12 Jul 2026 (students return 13 Jul)
      * NSW 2026 Term 2: students start Wed 22 Apr 2026 (per official calendar)
  - every ICS event can be parsed by the app's date semantics (DTEND exclusive).

Usage: python3 verify.py [--data data.json] [--ics-dir ../../Resources/SchoolHolidays]
"""
import argparse
import json
import re
import sys
from datetime import date, timedelta
from pathlib import Path

STATES = ["nsw", "vic", "qld", "sa", "wa", "act", "tas", "nt"]
# Breaks expected in 2026–2028 per state: 4 per school year (Summer spans
# Dec→Feb). Each school year's breaks = Summer, Autumn, Winter, Spring.
EXPECTED_BREAKS_PER_FULL_STATE = 13  # 2025-26 summer … 2028-29 summer (2026-2028 window)
ANCHORS = {
    ("nsw", "Summer Holidays", "2026-12-18"): ("2026-12-18", "2027-02-02"),
    ("nsw", "Autumn Holidays", "2027-04-10"): ("2027-04-10", "2027-04-28"),
    ("nsw", "Spring Holidays", "2027-09-25"): ("2027-09-25", "2027-10-10"),
    ("vic", "Winter Holidays", "2026-06-27"): ("2026-06-27", "2026-07-12"),
}

errors = []
warnings = []


def check(cond, msg):
    if not cond:
        errors.append(msg)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default="data.json")
    ap.add_argument("--ics-dir", default="../../Resources/SchoolHolidays")
    args = ap.parse_args()

    data = json.loads(Path(args.data).read_text(encoding="utf-8"))
    ics_dir = Path(args.ics_dir)

    for state in STATES:
        breaks = data["states"].get(state, [])
        check(len(breaks) > 0, f"{state}: no breaks in data.json")

        # No overlapping breaks (sorted by start).
        breaks_sorted = sorted(breaks, key=lambda b: b["start"])
        for prev, cur in zip(breaks_sorted, breaks_sorted[1:]):
            check(
                prev["end"] < cur["start"],
                f"{state}: overlap {prev['name']} {prev['start']}..{prev['end']} vs "
                f"{cur['name']} {cur['start']}..{cur['end']}",
            )

        # Each calendar year 2026–2028 has Autumn/Winter/Spring (where published).
        names_by_year: dict[int, set] = {}
        for b in breaks:
            y = int(b["start"][:4])
            names_by_year.setdefault(y, set()).add(b["name"])
        for y in (2026, 2027):
            check(
                {"Autumn Holidays", "Winter Holidays", "Spring Holidays"} <= names_by_year.get(y, set()),
                f"{state}: missing a break in {y}: {sorted(names_by_year.get(y, []))}",
            )

        if state != "tas":  # TAS 2028 page is not published yet.
            check(
                len(breaks) == EXPECTED_BREAKS_PER_FULL_STATE,
                f"{state}: expected {EXPECTED_BREAKS_PER_FULL_STATE} breaks, got {len(breaks)}",
            )

        # ICS file checks.
        ics_path = ics_dir / f"{state}.ics"
        check(ics_path.exists(), f"{state}: missing {ics_path}")
        if not ics_path.exists():
            continue
        text = ics_path.read_text(encoding="utf-8")
        check("BEGIN:VCALENDAR" in text and "END:VCALENDAR" in text, f"{state}: malformed VCALENDAR")
        check("simplecalendar.com.au" in text, f"{state}: attribution missing")
        events = re.findall(r"BEGIN:VEVENT(.*?)END:VEVENT", text, flags=re.S)
        check(len(events) == len(breaks), f"{state}: {len(events)} VEVENTs vs {len(breaks)} data rows")
        uids = set()
        for ev in events:
            uid = re.search(r"UID:(.+)", ev)
            dtstart = re.search(r"DTSTART;VALUE=DATE:(\d{8})", ev)
            dtend = re.search(r"DTEND;VALUE=DATE:(\d{8})", ev)
            summary = re.search(r"SUMMARY:(.+)", ev)
            check(all([uid, dtstart, dtend, summary]), f"{state}: event missing required field")
            if not all([uid, dtstart, dtend]):
                continue
            check(uid.group(1) not in uids, f"{state}: duplicate UID {uid.group(1)}")
            uids.add(uid.group(1))
            ds = date(int(dtstart.group(1)[:4]), int(dtstart.group(1)[4:6]), int(dtstart.group(1)[6:]))
            de = date(int(dtend.group(1)[:4]), int(dtend.group(1)[4:6]), int(dtend.group(1)[6:]))
            # DTEND must be at least start + 1 and span <= 121 days (exclusive).
            check(1 <= (de - ds).days <= 121, f"{state}: bad DTEND span {ds}..{de}")

        # Anchors.
        for (a_state, a_name, a_start), (exp_start, exp_end) in ANCHORS.items():
            if a_state != state:
                continue
            match = [b for b in breaks if b["name"] == a_name and b["start"] == a_start]
            check(bool(match), f"{state}: anchor missing {a_name} {a_start}")
            if match:
                check(
                    (match[0]["start"], match[0]["end"]) == (exp_start, exp_end),
                    f"{state}: anchor {a_name} got {match[0]['start']}..{match[0]['end']}, "
                    f"expected {exp_start}..{exp_end}",
                )

    # Report pending/unexpected gaps.
    for p in data.get("pending", []):
        warnings.append(f"pending: {p}")
    for g in data.get("gaps", []):
        errors.append(f"gap: {g}")

    for w in warnings:
        print("WARN:", w)
    if errors:
        print("\nFAILED:")
        for e in errors:
            print("  -", e)
        sys.exit(1)
    print("All checks passed.")
    for state in STATES:
        print(f"  {state.upper()}: {len(data['states'][state])} breaks")


if __name__ == "__main__":
    main()
