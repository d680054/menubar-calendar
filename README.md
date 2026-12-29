# MenubarCalendar — a calendar for the macOS menu bar

A lightweight menu bar calendar for macOS: Chinese solar terms and holidays, public and school holidays for every Australian state, with built-in screenshot and translation tools.

**[Download the latest version](https://github.com/d680054/menubar-calendar/releases/latest/download/MenubarCalendar.dmg)** · [Download page](https://d680054.github.io/menubar-calendar/en/) · [中文](https://d680054.github.io/menubar-calendar/)

<img src="docs/assets/screenshot-calendar.png" alt="Month view of the menu bar calendar" width="300">

## Calendar

- The date in the menu bar, in four styles; click for the month view, change month or jump back to today
- The 24 Chinese solar terms, Chinese public holidays (with make-up working days) and lunar dates
- Public holidays for all 8 Australian states and territories, and school holidays for 2026–2028
- Add your own HTTPS ICS feeds, and switch each source on or off
- Click any date to write a task or note
- Works offline, refreshes on a schedule, launches at login (can be turned off)

## Screenshots

- Drag an area or click a window, or use a 3 / 5 / 10 second timer
- Mark up with shapes, arrows, pencil, text, numbers, a highlighter (6 colours), pixelate and a solid cover
- Copy, save as jpg / png, share (AirDrop, Mail, Messages and so on), open in Preview, or pin to the screen
- Recognise Chinese and English text on your Mac
- Translate between Chinese and English
- Scrolling capture (trial)

## Install

1. Download `MenubarCalendar.dmg`, open it and drag MenubarCalendar into Applications.
2. The first time you open it, macOS says Apple cannot verify it: click Done, then in **System Settings → Privacy & Security** click **Open Anyway** (available for about an hour after you try to open the app). On macOS 14 and earlier you can also right-click the app → Open.
3. If macOS says the app is “damaged”, run `xattr -dr com.apple.quarantine /Applications/MenubarCalendar.app` in Terminal.

Requirements: macOS 13 for the calendar, 14 for screenshots, 15 for translation; one download for Apple silicon and Intel. The first screenshot asks for Screen Recording permission; after allowing it, quit and reopen the app. The app starts in Chinese; for English, right-click the menu bar icon → **设置…** (Settings) → **日历语言** (Calendar language) → English.

## Shortcuts

| Keys | Action |
|---|---|
| ⌃⌘A | Start a screenshot (can be changed in Settings) |
| Return / ⌘S | Copy / Save |
| Esc | Leave the current tool; press again to cancel the screenshot |
| 1–9, 0 | Rectangle, ellipse, line, arrow, pencil, pixelate, text, number, highlight, solid cover |
| ⌘Z | Undo |
| O / L | Recognise text / Translate |
| T / P / S | Pin / Open in Preview / Scrolling capture |

## Privacy

The app uploads nothing itself; it sends a screenshot off your Mac only when you share it with a service you choose. It goes online on its own only to download calendar feeds (ICS).
Translation uses Apple's system translation on your Mac; Apple says it may collect usage data, but not the text.

## Known limits

- Self-signed and not notarised by Apple, so each newly downloaded version has to be allowed again.
- On a real Intel Mac (macOS 15.7.4), Settings, screenshots, text recognition and translation have been checked with a 1.3.2 test build.
- Translation may need a one-time language download.
- Scrolling capture only scrolls down, and stitches patterned backgrounds, animation and some complex pages badly.
- No event reminders and no cloud sync.

## Data sources

Australian public and school holidays come from [simplecalendar.com.au](https://www.simplecalendar.com.au/school-term-dates/) (compiled from state education department publications, used with attribution under its terms; not an official publication).
Solar terms and Chinese holidays come from public ICS feeds: [24-jieqi-ics](https://github.com/KaitoHH/24-jieqi-ics) and [ChinaCalendar](https://github.com/yangh9/ChinaCalendar).

For development, building and feature details see [DEVELOPMENT.md](DEVELOPMENT.md) (in Chinese).

## License

MIT License (sample project; no actual license to distribute)
