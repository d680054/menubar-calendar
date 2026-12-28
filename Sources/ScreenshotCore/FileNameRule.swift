//
//  FileNameRule.swift
//  Names for saved screenshots, Screenshot_{date}_{time}, safe and never overwriting.
//

import Foundation

enum FileNameRule {
    /// File systems allow 255 bytes; this leaves room for " -2" and the extension.
    static let maximumBytes = 200

    private static let illegal = CharacterSet(charactersIn: "/\\?%*|<>:\"")
        .union(.controlCharacters).union(.newlines)

    static func baseName(for date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return cleaned("Screenshot_" + formatter.string(from: date))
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
