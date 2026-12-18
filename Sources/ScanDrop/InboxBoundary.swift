import Foundation

enum InboxBoundary {
    static let direct = URL(filePath: "/Users/Shared/ScanDrop", directoryHint: .isDirectory)

    // Switching the watched path does not disable sharing of the device inbox.
    static func overlapsDirect(_ location: URL) -> Bool {
        let target = components(location)
        let reserved = components(direct)
        if target.starts(with: reserved) || reserved.starts(with: target) { return true }

        // Match volume aliases by directory identity as well as by spelling.
        var expected = stat()
        guard lstat(direct.path, &expected) == 0 else { return errno != ENOENT }
        var ancestor = location.standardizedFileURL
        while ancestor.path != "/" {
            var info = stat()
            if stat(ancestor.path, &info) == 0, info.st_dev == expected.st_dev, info.st_ino == expected.st_ino {
                return true
            }
            let parent = ancestor.deletingLastPathComponent()
            if parent.path == ancestor.path { break }
            ancestor = parent
        }
        return false
    }

    private static func components(_ location: URL) -> [String] {
        let parts = location.resolvingSymlinksInPath().standardizedFileURL.pathComponents.map {
            $0.precomposedStringWithCanonicalMapping.lowercased()
        }
        let volume = ["/", "system", "volumes", "data"]
        return parts.starts(with: volume) ? ["/"] + parts.dropFirst(volume.count) : parts
    }
}
