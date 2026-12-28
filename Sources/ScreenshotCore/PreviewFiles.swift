//
//  PreviewFiles.swift
//  Images handed to Preview, kept in a private folder of the temporary
//  directory. Each is tagged, and only tagged files are ever deleted.
//

import Foundation

enum PreviewFiles {
    static let marker = "com.example.menubar-calendar.preview"
    static let lifetime: TimeInterval = 24 * 60 * 60

    static var folder: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("MenubarCalendar-Preview", isDirectory: true)
    }

    /// A real directory, not a link to one.
    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]))
            .map { $0.isDirectory == true && $0.isSymbolicLink != true } ?? false
    }

    /// Writes a new file (never over an existing one) and tags it as ours.
    static func write(_ data: Data, baseName: String, ext: String, in folder: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        guard isDirectory(folder) else { throw CocoaError(.fileWriteUnknown) }
        let url = FileNameRule.unusedURL(in: folder, baseName: baseName, ext: ext) {
            FileManager.default.fileExists(atPath: $0.path)
        }
        try data.write(to: url, options: .withoutOverwriting)
        _ = url.withUnsafeFileSystemRepresentation {
            setxattr($0, marker, "1", 1, 0, XATTR_NOFOLLOW)
        }
        return url
    }

    private static func isOurs(_ url: URL) -> Bool {
        url.withUnsafeFileSystemRepresentation { getxattr($0, marker, nil, 0, 0, XATTR_NOFOLLOW) } >= 0
    }

    /// Removes our own regular files not changed for a day. Nothing else.
    static func clean(_ folder: URL, now: Date = Date()) {
        guard isDirectory(folder), let files = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil, options: []) else { return }
        for url in files {
            guard let values = try? url.resourceValues(
                    forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true,
                  let changed = values.contentModificationDate,
                  now.timeIntervalSince(changed) > lifetime, isOurs(url) else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }
}
