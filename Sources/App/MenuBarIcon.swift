//
//  MenuBarIcon.swift
//  Draws the calendar-page menu bar icon (red month header + day number).
//

import AppKit

/// Menu bar / preview icon: a small calendar page with the month on a red
/// header and the day number below.
func makeCalendarPageIcon(day: Int, month: String, size: NSSize = NSSize(width: 18, height: 18)) -> NSImage {
    let image = NSImage(size: size, flipped: false) { rect in
        let red = NSColor(srgbRed: 0.93, green: 0.26, blue: 0.24, alpha: 1.0)
        let body = NSBezierPath(
            roundedRect: rect.insetBy(dx: 0.5, dy: 0.5),
            xRadius: 4,
            yRadius: 4
        )
        NSColor.white.setFill()
        body.fill()

        let headerHeight: CGFloat = 5.5
        NSGraphicsContext.current?.saveGraphicsState()
        body.addClip()
        red.setFill()
        NSRect(
            x: rect.minX,
            y: rect.maxY - headerHeight,
            width: rect.width,
            height: headerHeight
        ).fill()
        NSGraphicsContext.current?.restoreGraphicsState()

        let monthAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 4.5, weight: .bold),
            .foregroundColor: NSColor.white
        ]
        let monthString = NSAttributedString(string: month, attributes: monthAttrs)
        let monthSize = monthString.size()
        monthString.draw(at: NSPoint(
            x: rect.midX - monthSize.width / 2,
            y: rect.maxY - headerHeight + (headerHeight - monthSize.height) / 2
        ))

        let dayAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: day > 9 ? 10 : 11, weight: .semibold),
            .foregroundColor: NSColor(white: 0.12, alpha: 1.0)
        ]
        let dayString = NSAttributedString(string: "\(day)", attributes: dayAttrs)
        let daySize = dayString.size()
        dayString.draw(at: NSPoint(
            x: rect.midX - daySize.width / 2,
            y: (rect.maxY - headerHeight - daySize.height) / 2 + 0.5
        ))
        return true
    }
    image.isTemplate = false
    return image
}

/// Rounded white card with just the day number, used for the "day number" mode.
func makeDayNumberIcon(day: Int, size: NSSize = NSSize(width: 18, height: 18)) -> NSImage {
    let image = NSImage(size: size, flipped: false) { rect in
        let card = NSBezierPath(
            roundedRect: rect.insetBy(dx: 0.5, dy: 0.5),
            xRadius: 4,
            yRadius: 4
        )
        NSColor.white.setFill()
        card.fill()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: day > 9 ? 10.5 : 12, weight: .semibold),
            .foregroundColor: NSColor(white: 0.12, alpha: 1.0)
        ]
        let text = NSAttributedString(string: "\(day)", attributes: attrs)
        let textSize = text.size()
        text.draw(at: NSPoint(
            x: rect.midX - textSize.width / 2,
            y: rect.midY - textSize.height / 2
        ))
        return true
    }
    image.isTemplate = false
    return image
}

/// Sample text used in the settings preview for text-based modes.
func menuBarPreviewText(for mode: MenuBarDisplayMode, language: String) -> String {
    let day = Calendar.current.component(.day, from: Date())
    let f = DateFormatter()
    f.locale = Locale(identifier: language == "en" ? "en_US" : "zh_CN")
    switch mode {
    case .dateOnly:
        return ""
    case .dateNumber:
        return "\(day)"
    case .dateDayMonth:
        f.dateFormat = language == "en" ? "d MMM" : "M月d日"
        return f.string(from: Date())
    case .dateWeekdayDayMonth:
        f.dateFormat = language == "en" ? "EEE d MMM" : "EEE M月d日"
        return f.string(from: Date())
    }
}
