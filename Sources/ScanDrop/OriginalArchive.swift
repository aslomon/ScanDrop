import CryptoKit
import Darwin
import Foundation
import ScanCore

struct OriginalArchive: Sendable {
    let folder: URL
    let identity: OriginalArchiveIdentity
    let protected: [URL]

    func copy(_ source: URL, receiptID: String, expectedHash: String) throws -> URL {
        guard UUID(uuidString: receiptID) != nil else { throw Self.invalidOriginal }
        let filename = receiptID + ".pdf"
        try OriginalArchiveDirectory.use(folder, protected: protected, expecting: identity) { destination, _ in
            if try !Self.verifyExisting(filename, in: destination, hash: expectedHash) {
                try stageAndPublish(source, filename: filename, in: destination, expectedHash: expectedHash)
            }
            // A previous attempt may have published the file but failed to sync the directory.
            guard fsync(destination) == 0 else { throw Self.writeFailed }
        }
        return folder.appending(path: filename)
    }

    private func stageAndPublish(_ source: URL, filename: String, in destination: Int32, expectedHash: String) throws {
        let temporary = "." + UUID().uuidString + ".partial"
        let descriptor = openat(destination, temporary, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw Self.writeFailed }
        let output = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { _ = unlinkat(destination, temporary, 0) }
        guard fchmod(descriptor, 0o600) == 0, OriginalArchiveAccess.clearInheritedGrants(descriptor),
            let info = Self.regularFile(descriptor), info.st_uid == geteuid(), info.st_mode & 0o777 == 0o600
        else { throw Self.writeFailed }
        try Self.copyBytes(source, to: output, expectedHash: expectedHash)
        guard fsync(descriptor) == 0 else { throw Self.writeFailed }
        try OriginalArchiveDirectory.use(folder, protected: protected, expecting: identity) { _, _ in
            guard renameatx_np(destination, temporary, destination, filename, UInt32(RENAME_EXCL)) != 0 else { return }
            guard errno == EEXIST else { throw Self.writeFailed }
            guard try Self.verifyExisting(filename, in: destination, hash: expectedHash) else { throw Self.writeFailed }
        }
    }

    private static func copyBytes(_ source: URL, to output: FileHandle, expectedHash: String) throws {
        try OriginalArchiveDirectory.openDirectory(source.deletingLastPathComponent()) { directory in
            let descriptor = openat(directory, source.lastPathComponent, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard descriptor >= 0 else { throw invalidOriginal }
            let input = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            guard regularFile(descriptor) != nil,
                try digest(input, copyingTo: output) == expectedHash
            else { throw invalidOriginal }
        }
        try output.seek(toOffset: 0)
        guard try digest(output) == expectedHash else { throw writeFailed }
    }

    private static func verifyExisting(_ filename: String, in directory: Int32, hash: String) throws -> Bool {
        let descriptor = openat(directory, filename, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if descriptor < 0, errno == ENOENT { return false }
        guard descriptor >= 0 else { throw nameConflict }
        let input = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        guard let info = regularFile(descriptor), info.st_uid == geteuid(),
            info.st_mode & (S_IRWXG | S_IRWXO) == 0,
            OriginalArchiveAccess.hasNoGrants(descriptor),
            try digest(input) == hash
        else { throw nameConflict }
        var named = stat()
        guard fstatat(directory, filename, &named, AT_SYMLINK_NOFOLLOW) == 0,
            OriginalArchiveIdentity(named) == OriginalArchiveIdentity(info)
        else { throw nameConflict }
        guard fsync(descriptor) == 0 else { throw writeFailed }
        return true
    }

    private static func regularFile(_ descriptor: Int32) -> stat? {
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
            info.st_nlink == 1, info.st_flags & UInt32(SF_DATALESS) == 0
        else { return nil }
        return info
    }

    private static func digest(_ input: FileHandle, copyingTo output: FileHandle? = nil) throws -> String {
        var hash = SHA256()
        while let block = try input.read(upToCount: 1_048_576), !block.isEmpty {
            try output?.write(contentsOf: block)
            hash.update(data: block)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static var invalidOriginal: Problem {
        Problem(L("Das gespeicherte Original konnte nicht verifiziert werden."))
    }

    private static var nameConflict: Problem {
        Problem(L("Unter der Dokument-ID liegt bereits eine andere oder nicht private Datei."))
    }

    private static var writeFailed: Problem {
        Problem(L("Die Originalkopie konnte nicht sicher gespeichert werden."))
    }
}
