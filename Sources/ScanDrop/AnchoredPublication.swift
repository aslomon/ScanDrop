import CryptoKit
import Darwin
import Foundation
import ScanCore

struct AnchoredPublication {
    let path: URL
    let identity: OriginalArchiveIdentity
    private let descriptor: Int32

    struct StagedCopy {
        let identity: String
        fileprivate let directory: Int32
    }

    static func withDestination<T>(_ folder: Folder, _ action: (Self) throws -> T) throws -> T {
        let path = folder.location.standardizedFileURL
        try checkBoundary(path)
        return try open(path) { descriptor in
            let identity = try directoryIdentity(descriptor)
            guard folder.identity == nil || folder.identity == identity else { throw changedDestination }
            return try action(Self(path: path, identity: identity, descriptor: descriptor))
        }
    }

    func withCopy<T>(of source: URL, hash: String, _ action: (StagedCopy) throws -> T) throws -> T {
        let name = ".scandrop-" + UUID().uuidString + ".partial"
        guard mkdirat(descriptor, name, 0o700) == 0 else { throw Self.writeFailed }
        defer { _ = unlinkat(descriptor, name, AT_REMOVEDIR) }

        let staging = openat(descriptor, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard staging >= 0 else { throw Self.writeFailed }
        defer { close(staging) }

        var info = stat()
        guard OriginalArchiveAccess.clearInheritedGrants(staging), fstat(staging, &info) == 0, info.st_uid == geteuid(),
            info.st_mode & (S_IRWXG | S_IRWXO) == 0
        else { throw Self.writeFailed }

        let copy = openat(staging, Self.stagedName, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard copy >= 0 else { throw Self.writeFailed }
        let output = FileHandle(fileDescriptor: copy, closeOnDealloc: true)
        defer { _ = unlinkat(staging, Self.stagedName, 0) }

        guard OriginalArchiveAccess.clearInheritedGrants(copy) else { throw Self.writeFailed }
        try Self.copyBytes(source, to: output, hash: hash)
        guard fsync(copy) == 0, fstat(copy, &info) == 0 else { throw Self.writeFailed }
        return try action(StagedCopy(identity: Library.identity(info), directory: staging))
    }

    func commit(_ copy: StagedCopy, as name: String) throws {
        try checkPath()
        guard renameatx_np(copy.directory, Self.stagedName, descriptor, name, UInt32(RENAME_EXCL)) == 0
        else { throw Self.writeFailed }
    }

    func confirm(_ copy: StagedCopy, named name: String) throws {
        try checkPath()
        var info = stat()
        guard fstatat(descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
            try Library.identity(info) == copy.identity
        else { throw Self.changedDestination }
        // Some registered filesystems cannot synchronize directories.
        guard fsync(descriptor) == 0 || errno == EINVAL || errno == ENOTSUP else { throw Self.writeFailed }
    }

    private static let stagedName = "document.pdf"

    private func checkPath() throws {
        try Self.checkBoundary(path)
        try Self.open(path) {
            guard try Self.directoryIdentity($0) == identity else { throw Self.changedDestination }
        }
    }

    private static func checkBoundary(_ path: URL) throws {
        guard !InboxBoundary.overlapsDirect(path) else {
            throw Problem(L("Der WLAN-Eingang darf kein Ablageziel sein."))
        }
    }

    private static func open<T>(_ path: URL, _ action: (Int32) throws -> T) throws -> T {
        let result: Result<T, Error>
        do { result = try OriginalArchiveDirectory.openDirectory(path) { descriptor in Result { try action(descriptor) } } } catch
        { throw changedDestination }
        return try result.get()
    }

    private static func directoryIdentity(_ descriptor: Int32) throws -> OriginalArchiveIdentity {
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw changedDestination }
        return OriginalArchiveIdentity(info)
    }

    private static func copyBytes(_ source: URL, to output: FileHandle, hash: String) throws {
        let descriptor = Darwin.open(source.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw changedSource }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw changedSource }
        _ = try Library.identity(info)

        guard fcopyfile(descriptor, output.fileDescriptor, nil, copyfile_flags_t(COPYFILE_DATA)) == 0
        else { throw writeFailed }
        try output.seek(toOffset: 0)
        var digest = SHA256()
        while let block = try output.read(upToCount: 1_048_576), !block.isEmpty {
            digest.update(data: block)
        }
        let verified = digest.finalize().map { String(format: "%02x", $0) }.joined()
        guard verified == hash else { throw Problem(L("Kopie stimmt nicht überein.")) }
    }

    private static var changedSource: Problem {
        Problem(L("Original oder Vorschau wurde verändert. Bitte erneut importieren."))
    }

    private static var changedDestination: Problem {
        Problem(L("Zielordner nicht erreichbar oder geändert."))
    }

    private static var writeFailed: Problem {
        Problem(L("Zieldatei existiert bereits oder Ziel nicht beschreibbar. Bitte Namen und Ordner prüfen."))
    }
}
