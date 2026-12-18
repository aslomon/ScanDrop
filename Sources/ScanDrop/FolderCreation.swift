import Darwin
import ScanCore
import Foundation

@MainActor
struct CreatedDestination {
    let folder: Folder
    private let identity: stat
    private let inbox: Bool

    init(parent: URL, name: String, detail: String, desk: Desk, inbox: Bool = false) throws {
        self.inbox = inbox
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanName.hasPrefix("."), cleanName.utf8.count <= 255,
            !cleanName.contains("/"), !cleanName.contains(":"),
            cleanName.rangeOfCharacter(from: .controlCharacters) == nil
        else {
            throw Problem(L("Gib einen sichtbaren Ordnernamen ohne Schrägstrich, Doppelpunkt oder Steuerzeichen ein."))
        }
        let cleanDetail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanDetail.count <= 500 else {
            throw Problem(L("Kürze die Beschreibung auf höchstens 500 Zeichen."))
        }
        let base = parent.standardizedFileURL
        guard base.resolvingSymlinksInPath().path == base.path else {
            throw Problem(L("Dieser Speicherort wurde geändert. Wähle den Ordner erneut."))
        }
        let location = base.appending(path: cleanName, directoryHint: .isDirectory)
        try Self.validate(location, desk: desk, inbox: inbox)
        guard (try? base.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) == true else {
            throw Problem(L("Wähle einen verfügbaren Ordner auf diesem Mac oder einem lokalen Laufwerk."))
        }
        let parentDescriptor = open(base.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard parentDescriptor >= 0 else { throw Self.creationError(errno) }
        defer { close(parentDescriptor) }
        var parentInfo = stat()
        guard fstat(parentDescriptor, &parentInfo) == 0, parentInfo.st_flags & UInt32(SF_DATALESS) == 0 else {
            throw Problem(L("Dieser Speicherort ist nicht lokal verfügbar."))
        }

        guard mkdirat(parentDescriptor, cleanName, 0o700) == 0 else { throw Self.creationError(errno) }
        var info = stat()
        guard fstatat(parentDescriptor, cleanName, &info, AT_SYMLINK_NOFOLLOW) == 0,
            info.st_mode & S_IFMT == S_IFDIR
        else {
            throw Problem(L("Der Ordner wurde angelegt, ist aber nicht mehr erreichbar. Prüfe den Speicherort im Finder."))
        }
        identity = info
        folder = Folder(location: location, detail: cleanDetail, identity: OriginalArchiveIdentity(info))
    }

    func save(to desk: Desk) throws {
        let location = folder.location
        try Self.validate(location, desk: desk, inbox: inbox)
        var current = stat()
        guard location.resolvingSymlinksInPath().path == location.path,
            lstat(location.path, &current) == 0, current.st_mode & S_IFMT == S_IFDIR,
            current.st_dev == identity.st_dev, current.st_ino == identity.st_ino,
            current.st_birthtimespec.tv_sec == identity.st_birthtimespec.tv_sec,
            current.st_birthtimespec.tv_nsec == identity.st_birthtimespec.tv_nsec
        else {
            throw Problem(L("Der Ordner ist nicht mehr am gewählten Speicherort verfügbar. Prüfe den Pfad im Finder."))
        }

        var next = desk.preferences
        if inbox { next.inbox = location } else { next.folders.append(folder) }
        do {
            try desk.store.save(next)
            desk.preferences = next
            if inbox { desk.candidates = [:]; desk.watchError = nil }
        } catch {
            throw Problem(
                L(
                    "Der Ordner ist im Finder vorhanden. ScanDrop konnte den Ordner nicht speichern. %@",
                    error.localizedDescription)
            )
        }
    }

    private static func validate(_ location: URL, desk: Desk, inbox: Bool) throws {
        guard inbox || !InboxBoundary.overlapsDirect(location) else {
            throw Problem(L("Wähle einen Zielordner außerhalb des WLAN-Eingangs."))
        }
        let path = components(location)
        let blocked = inbox ? desk.preferences.folders.map(\.location) : []
        for protected in [desk.preferences.inbox, desk.store.root] + blocked
            + [desk.preferences.originalArchive].compactMap({ $0 })
        {
            let protectedPath = components(protected.resolvingSymlinksInPath())
            guard !path.starts(with: protectedPath), !protectedPath.starts(with: path) else {
                throw Problem(L("Eingang, Zielordner und App-Daten müssen getrennt bleiben."))
            }
        }
        guard
            !desk.preferences.folders.contains(where: {
                components($0.location.resolvingSymlinksInPath()) == path
            })
        else {
            throw Problem(L("Dieser Ordner ist bereits als Ablageziel eingetragen."))
        }
    }

    private static func components(_ location: URL) -> [String] {
        location.standardizedFileURL.pathComponents.map { $0.precomposedStringWithCanonicalMapping.lowercased() }
    }

    private static func creationError(_ code: Int32) -> Problem {
        switch code {
        case EEXIST: Problem(L("An diesem Speicherort gibt es schon einen Eintrag mit diesem Namen."))
        case EACCES, EPERM, EROFS: Problem(L("ScanDrop darf an diesem Speicherort keinen Ordner anlegen."))
        case ENOENT, ENOTDIR, ELOOP: Problem(L("Dieser Speicherort ist nicht mehr verfügbar. Wähle den Ordner erneut."))
        case ENOSPC, EDQUOT: Problem(L("Auf diesem Laufwerk ist kein Speicherplatz für den neuen Ordner frei."))
        case ENAMETOOLONG: Problem(L("Der Name oder der Speicherpfad ist zu lang."))
        default: Problem(L("Der Ordner konnte nicht angelegt werden. Prüfe den Speicherort im Finder."))
        }
    }
}
