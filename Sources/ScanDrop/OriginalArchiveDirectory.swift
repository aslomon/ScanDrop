import Darwin
import Foundation
import ScanCore

struct OriginalArchiveIdentity: Codable, Equatable, Sendable {
    private let device: Int32
    private let inode: UInt64
    private let birthTime: Int
    private let birthNanoseconds: Int

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
        birthTime = info.st_birthtimespec.tv_sec
        birthNanoseconds = info.st_birthtimespec.tv_nsec
    }
}

enum OriginalArchiveDirectory {
    static func use<T>(
        _ folder: URL,
        protected: [URL],
        expecting identity: OriginalArchiveIdentity? = nil,
        _ action: (Int32, OriginalArchiveIdentity) throws -> T
    ) throws -> T {
        try validateLocation(folder, protected: protected)
        return try openDirectory(folder) { descriptor in
            var info = stat()
            var volume = statfs()
            guard fstat(descriptor, &info) == 0, fstatfs(descriptor, &volume) == 0,
                volume.f_flags & UInt32(MNT_LOCAL) != 0, volume.f_flags & UInt32(MNT_RDONLY) == 0,
                info.st_flags & UInt32(SF_DATALESS) == 0,
                folderIsLocal(folder)
            else { throw unavailable }
            guard info.st_uid == geteuid(), info.st_mode & (S_IWGRP | S_IWOTH) == 0,
                OriginalArchiveAccess.hasNoWriteGrants(descriptor)
            else {
                throw Problem(L("Wähle einen eigenen Archivordner, in den andere Benutzer nicht schreiben können."))
            }
            let current = OriginalArchiveIdentity(info)
            guard identity == nil || identity == current else { throw unavailable }
            return try action(descriptor, current)
        }
    }

    static func openDirectory<T>(_ folder: URL, _ action: (Int32) throws -> T) throws -> T {
        guard folder.isFileURL, folder.host == nil || folder.host == "", folder.path.hasPrefix("/") else {
            throw unavailable
        }
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        var descriptor = open("/", flags)
        guard descriptor >= 0 else { throw unavailable }
        defer { close(descriptor) }
        for component in folder.pathComponents.dropFirst() {
            guard component != ".", component != ".." else { throw unavailable }
            let child = openat(descriptor, component, flags)
            guard child >= 0 else { throw unavailable }
            close(descriptor)
            descriptor = child
        }
        return try action(descriptor)
    }

    private static func validateLocation(_ folder: URL, protected: [URL]) throws {
        if InboxBoundary.overlapsDirect(folder) || protected.contains(where: { overlaps(folder, $0) }) {
            throw Problem(L("Das Originalarchiv muss von Eingang, App-Daten und Zielordnern getrennt sein."))
        }
        let library = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library")
        let synced = ["CloudStorage", "Mobile Documents"].map { library.appending(path: $0) }
        if synced.contains(where: { overlaps(folder, $0) }) { throw unavailable }
    }

    private static func overlaps(_ candidate: URL, _ other: URL) -> Bool {
        let first = components(candidate)
        let second = components(other)
        if first.starts(with: second) || second.starts(with: first) { return true }
        return containsIdentity(candidate, under: other) || containsIdentity(other, under: candidate)
    }

    private static func components(_ folder: URL) -> [String] {
        let parts = folder.standardizedFileURL.resolvingSymlinksInPath().pathComponents.map {
            $0.precomposedStringWithCanonicalMapping.lowercased()
        }
        let alias = ["/", "system", "volumes", "data"]
        return parts.starts(with: alias) ? ["/"] + parts.dropFirst(alias.count) : parts
    }

    private static func containsIdentity(_ folder: URL, under ancestor: URL) -> Bool {
        var sought = stat()
        guard stat(ancestor.path, &sought) == 0 else { return false }
        var current = folder.standardizedFileURL
        while current.path != "/" {
            var info = stat()
            if stat(current.path, &info) == 0, info.st_dev == sought.st_dev, info.st_ino == sought.st_ino {
                return true
            }
            current.deleteLastPathComponent()
        }
        return false
    }

    private static func folderIsLocal(_ folder: URL) -> Bool {
        let fresh = URL(fileURLWithPath: folder.path, isDirectory: true)
        guard let values = try? fresh.resourceValues(forKeys: [.isUbiquitousItemKey]) else { return false }
        return values.isUbiquitousItem != true
    }

    static var unavailable: Problem {
        Problem(L("Wähle erneut einen verfügbaren, lokalen Archivordner außerhalb von Cloud- und Netzwerkordnern."))
    }
}
