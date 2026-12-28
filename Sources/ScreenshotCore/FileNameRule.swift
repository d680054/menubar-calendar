//
//  FileNameRule.swift
//  Names for saved screenshots.
//

import Foundation

enum FileNameRule {
    /// "Screenshot_yyyy-MM-dd_HH-mm-ss" in local time.
    static func baseName(for date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return "Screenshot_" + formatter.string(from: date)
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
