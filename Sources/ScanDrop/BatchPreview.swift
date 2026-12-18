import Darwin
import ScanCore
import Foundation

struct BatchPreview: Sendable {
    static let maximumFiles = 500
    let root: URL
    var files: [Intake] = []
    var bytes = 0
    var skipped = 0
    var errors = 0
    var limitReached = false

    private static let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .isHiddenKey, .isPackageKey, .isAliasFileKey,
        .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
    ]

    static func scan(_ selectedFolder: URL, recursive: Bool, excluded: [URL], known: Set<String>) throws -> Self {
        let selection = try metadata(selectedFolder)
        guard selection.isDirectory, !selection.skip, let path = physicalPath(selectedFolder) else {
            throw Problem(L("Dieser Ordner ist lokal nicht verfügbar."))
        }
        let root = URL(fileURLWithPath: path, isDirectory: true)
        guard !isExcluded(root, excluded: excluded) else {
            throw Problem(L("Wähle einen Ordner außerhalb von ScanDrop und dem überwachten Eingang."))
        }
        let rootInfo = try metadata(root)
        guard rootInfo.isDirectory, !rootInfo.skip else { throw Problem(L("Dieser Ordner ist lokal nicht verfügbar.")) }
        var result = Self(root: root)
        var readErrors = 0
        let options: FileManager.DirectoryEnumerationOptions =
            recursive ? [.skipsPackageDescendants] : [.skipsSubdirectoryDescendants]
        guard
            let entries = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: Array(keys),
                options: options,
                errorHandler: { _, _ in
                    readErrors += 1
                    return true
                })
        else { throw Problem(L("Der gewählte Ordner kann nicht gelesen werden.")) }
        var visited = 0
        for case let url as URL in entries {
            try Task.checkCancellation()
            visited += 1
            if visited > 50_000 || result.files.count == maximumFiles {
                result.limitReached = true
                break
            }
            result.inspect(url, entries: entries, device: rootInfo.device, excluded: excluded, known: known)
        }
        result.errors += readErrors
        return result
    }

    private mutating func inspect(
        _ url: URL, entries: FileManager.DirectoryEnumerator, device: dev_t,
        excluded: [URL], known: Set<String>
    ) {
        guard !Self.isExcluded(url, excluded: excluded) else {
            entries.skipDescendants()
            skipped += 1
            return
        }
        do {
            let item = try Self.metadata(url)
            if item.skip || item.device != device {
                if item.isDirectory { entries.skipDescendants() }
                skipped += 1
            } else if !item.isDirectory, url.pathExtension.lowercased() == "pdf" {
                let intake = try Intake(url)
                if (1..<1_000_000_000).contains(intake.bytes), !known.contains(intake.stamp) {
                    files.append(intake)
                    bytes += intake.bytes
                } else {
                    skipped += 1
                }
            }
        } catch {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                entries.skipDescendants()
            }
            errors += 1
        }
    }

    static func revalidate(_ file: Intake, root: URL, excluded: [URL]) throws -> Intake {
        guard file.source.pathComponents.starts(with: root.pathComponents),
            file.source.path == physicalPath(file.source),
            !isExcluded(file.source, excluded: excluded), !(try metadata(file.source)).skip
        else {
            throw Problem(L("Datei ist nicht mehr lokal verfügbar."))
        }
        let current = try Intake(file.source)
        guard current.stamp == file.stamp else { throw Problem(L("Datei wurde seit der Vorschau geändert.")) }
        return current
    }

    static func checkCapacity(_ library: URL, bytes: Int) throws {
        let free = try library.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity ?? 0
        guard free > bytes * 3 + 250_000_000 else {
            throw Problem(L("Für diesen Stapel ist zu wenig Speicherplatz frei. Wähle einen kleineren Ordner."))
        }
    }

    private static func metadata(_ url: URL) throws -> (device: dev_t, isDirectory: Bool, skip: Bool) {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw Problem(L("Eintrag ist nicht lesbar.")) }
        let directory = info.st_mode & S_IFMT == S_IFDIR
        let singleFile = info.st_mode & S_IFMT == S_IFREG && info.st_nlink == 1
        if (!directory && !singleFile) || info.st_flags & UInt32(SF_DATALESS) != 0 || url.lastPathComponent.hasPrefix(".") {
            return (info.st_dev, directory, true)
        }
        let values = try url.resourceValues(forKeys: keys)
        let cloudOnly =
            values.isUbiquitousItem == true && values.ubiquitousItemDownloadingStatus != .current
            && values.ubiquitousItemDownloadingStatus != .downloaded
        return (
            info.st_dev, directory, cloudOnly || values.isHidden == true || values.isPackage == true || values.isAliasFile == true
        )
    }

    private static func isExcluded(_ url: URL, excluded: [URL]) -> Bool {
        let path = url.path.lowercased()
        return excluded.contains { directory in
            let blocked = (physicalPath(directory) ?? directory.standardizedFileURL.path).lowercased()
            return path == blocked || path.hasPrefix(blocked + "/")
        }
    }

    private static func physicalPath(_ url: URL) -> String? {
        guard let resolved = realpath(url.path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
