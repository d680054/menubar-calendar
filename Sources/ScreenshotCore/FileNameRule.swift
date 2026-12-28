//
//  FileNameRule.swift
//  Names for saved screenshots, from a template of literal text and {tags}.
//

import Foundation

enum FileNameRule {
    static let defaultTemplate = "Screenshot_{date}_{time}"
    /// In the order the settings offer them.
    static let tags = ["date", "time", "scale", "year", "month", "day", "hour", "minute", "second", "weekday"]
    /// File systems allow 255 bytes; this leaves room for " -2" and the extension.
    static let maximumBytes = 200

    private static let illegal = CharacterSet(charactersIn: "/\\?%*|<>:\"")
        .union(.controlCharacters).union(.newlines)

    static func baseName(for date: Date, template: String = defaultTemplate, scale: CGFloat = 1,
                         timeZone: TimeZone = .current) -> String {
        let name = cleaned(expand(template, date: date, scale: scale, timeZone: timeZone))
        return name.isEmpty
            ? cleaned(expand(defaultTemplate, date: date, scale: scale, timeZone: timeZone)) : name
    }

    private static func expand(_ template: String, date: Date, scale: CGFloat, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        func format(_ pattern: String) -> String {
            formatter.dateFormat = pattern
            return formatter.string(from: date)
        }
        let patterns = ["date": "yyyy-MM-dd", "time": "HH-mm-ss", "year": "yyyy", "month": "MM",
                        "day": "dd", "hour": "HH", "minute": "mm", "second": "ss", "weekday": "EEE"]
        var result = template
        for tag in tags {
            // As Xnip does: @2x for Retina captures, otherwise @1x.
            let value = tag == "scale" ? "@\(max(1, Int(scale.rounded())))x" : format(patterns[tag]!)
            result = result.replacingOccurrences(of: "{\(tag)}", with: value)
        }
        return result
    }

    /// No separators or unsafe characters, no leading dots, limited length.
    static func cleaned(_ name: String) -> String {
        var result = String(String.UnicodeScalarView(name.unicodeScalars.filter { !illegal.contains($0) }))
        while let first = result.first, first == "." || first.isWhitespace { result.removeFirst() }
        while result.utf8.count > maximumBytes { result.removeLast() }
        while let last = result.last, last.isWhitespace { result.removeLast() }
        return result
    }

    /// First unused "name.ext", "name-2.ext", … in `folder`.
    static func unusedURL(in folder: URL, baseName: String, ext: String,
                          exists: (URL) -> Bool) -> URL {
        var url = folder.appendingPathComponent("\(baseName).\(ext)")
        var index = 2
        while exists(url) {
            url = folder.appendingPathComponent("\(baseName)-\(index).\(ext)")
            index += 1
        }
        return url
    }
}
