import Foundation
import ScanCore

struct Intake: Sendable {
    let source: URL
    let stamp: String
    let bytes: Int

    init(_ url: URL) throws {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_flags & UInt32(SF_DATALESS) == 0,
            url.resolvingSymlinksInPath().path == url.standardizedFileURL.path
        else {
            throw Problem(L("PDF ist nicht lokal oder enthält eine Verknüpfung."))
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard url.pathExtension.lowercased() == "pdf", attributes[.type] as? FileAttributeType == .typeRegular,
            let count = attributes[.referenceCount] as? NSNumber, count.intValue == 1,
            let size = attributes[.size] as? NSNumber, let date = attributes[.modificationDate] as? Date,
            let inode = attributes[.systemFileNumber] as? NSNumber
        else {
            throw Problem(L("Nur lokale PDF-Dateien ohne Verknüpfungen werden verarbeitet."))
        }
        bytes = size.intValue
        stamp = "\(inode)-\(info.st_dev)-\(size)-\(date.timeIntervalSince1970)"
        source = url
    }
}

extension Library {
    func capture(_ receipt: Receipt, existing: [Receipt]) throws -> Receipt {
        var item = receipt
        let original = file(item.id, "original.pdf")
        if !FileManager.default.fileExists(atPath: original.path) {
            if let prior = try stage(item, to: original, existing: existing) {
                item.repeatOf = prior.id
                item.stage = .review
                return item
            }
        }
        let hash = try Self.digest(original)
        if let prior = item.hash, prior != hash { throw Problem(L("Das Original wurde verändert.")) }
        item.hash = hash
        let output = file(item.id, "searchable.pdf")
        let temporary = file(item.id, UUID().uuidString + ".pdf")
        let result = try PDFEngine.process(source: original, destination: temporary, mode: item.scanMode ?? .documents)
        let pages = result.pages
        item.sourcePages = result.sourcePages
        item.embeddedPageCount = result.embeddedPageCount
        guard !pages.isEmpty else { throw Problem(L("Das Dokument enthält keine Seiten.")) }
        try JSONEncoder().encode(pages).write(to: file(item.id, "pages.json"), options: .atomic)
        try Self.replace(temporary, output)
        item.derivativeHash = try Self.digest(output)
        try index.replace(id: item.id, title: item.name, pages: pages, vectors: [])
        item.pages = pages.count
        item.firstTextPage = pages.firstIndex { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map { $0 + 1 }
        // Keep a complete line boundary for naming, independently of the similarity sample.
        if let page = pages.first {
            let excerpt = String(decoding: page.utf8.prefix(4096), as: UTF8.self)
            item.namingExcerpt =
                page.utf8.count <= 4096
                ? excerpt : String(excerpt.prefix(upTo: excerpt.lastIndex(where: \.isNewline) ?? excerpt.startIndex))
        }
        item.sample = String(pages.prefix(3).map { String($0.prefix(1200)) }.joined(separator: "\n").prefix(2400))
        item.stage = .review
        item.issue = Self.reviewNotice(result)
        classify(&item, pages: pages, existing: existing)
        return item
    }

    private static func reviewNotice(_ result: ProcessedScan) -> String? {
        if result.orderUnclear {
            return L("Seitennummern fehlen oder sind mehrdeutig. Bitte die ursprüngliche Reihenfolge prüfen.")
        }
        if !result.sourcePages.elementsEqual(1...result.pages.count) {
            return L("Nach Seitennummern sortiert. Bitte die neue Reihenfolge vor der Ablage prüfen.")
        }
        return result.pages.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            ? L("Kein Text erkannt. Bitte Seiten prüfen.") : nil
    }

    private func stage(_ item: Receipt, to original: URL, existing: [Receipt]) throws -> Receipt? {
        let input = try Intake(item.source)
        guard input.stamp == item.stamp else { throw Problem(L("Datei hat sich seit dem Eingang geändert.")) }
        guard input.bytes > 0, input.bytes < 1_000_000_000 else { throw Problem(L("PDF leer oder zu groß (max. 1 GB).")) }
        let free = try root.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity ?? 0
        guard free > input.bytes * 3 + 250_000_000 else { throw Problem(L("Zu wenig Speicherplatz für die Verarbeitung.")) }
        let temp = file(item.id, "incoming.partial")
        let descriptor = open(item.source.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { throw Problem(L("Quelldatei nicht lesbar.")) }
        let source = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { source.closeFile() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
            info.st_nlink == 1, input.stamp.hasPrefix("\(info.st_ino)-\(info.st_dev)-"), info.st_flags & UInt32(SF_DATALESS) == 0
        else { throw Problem(L("Quelle geändert.")) }
        try Data().write(to: temp, options: .atomic)
        let target = try FileHandle(forWritingTo: temp)
        defer { target.closeFile() }
        var copied = 0
        while let chunk = try source.read(upToCount: 1_048_576), !chunk.isEmpty {
            copied += chunk.count
            guard copied <= input.bytes else { throw Problem(L("Übertragung läuft noch.")) }
            try target.write(contentsOf: chunk)
        }
        try target.synchronize()
        guard copied == input.bytes, try Intake(item.source).stamp == item.stamp else {
            throw Problem(L("Übertragung unvollständig. Bitte erneut prüfen."))
        }
        if let prior = try existingCopy(of: temp, among: existing) {
            try FileManager.default.removeItem(at: temp)
            return prior
        }
        try FileManager.default.moveItem(at: temp, to: original)
        return nil
    }

    private static func replace(_ source: URL, _ destination: URL) throws {
        if rename(source.path, destination.path) != 0 { throw Problem(L("PDF konnte nicht gesichert werden.")) }
    }

    static func identity(_ url: URL) throws -> String {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw Problem(L("Lokale Datei nicht verfügbar.")) }
        return try identity(info)
    }

    static func identity(_ info: stat) throws -> String {
        guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1, info.st_flags & UInt32(SF_DATALESS) == 0
        else {
            throw Problem(L("Lokale Datei nicht verfügbar."))
        }
        return "\(info.st_dev)-\(info.st_ino)-\(info.st_birthtimespec.tv_sec)-\(info.st_birthtimespec.tv_nsec)"
    }

    func indexName(_ value: Receipt) throws -> Receipt {
        var item = value
        do {
            try index.rename(id: item.id, title: item.name)
            item.pendingRename = nil
        } catch { item.pendingRename = true }
        try save(item)
        return item
    }

    func recover(_ item: inout Receipt) throws {
        guard let output = item.exported, item.stage != .filed || item.undoPending == true else { return }
        try item.verifyOutputDirectory()
        do {
            guard try Self.identity(output) == item.outputIdentity,
                try Self.digest(output) == item.outputHash
            else { throw Problem(L("Andere Ausgabedatei.")) }
            item.stage = .filed
            item.issue = nil
        } catch {
            // An inaccessible volume must never turn a possibly completed export into a new filing.
            let parent = output.deletingLastPathComponent()
            var info = stat()
            guard parent.resolvingSymlinksInPath().path == parent.path,
                lstat(parent.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
                item.outputIdentity?.hasPrefix("\(info.st_dev)-") == true,
                lstat(output.path, &info) != 0, errno == ENOENT
            else { throw Problem(L("Ablage konnte nicht bestätigt werden. Bitte Ziel prüfen und ScanDrop neu starten.")) }
            if item.undoPending == true {
                item = try completeUndo(item, url: output)
                return
            }
            item.clearPublication()
            item.issue = L("Ablage unterbrochen. Bitte das Ziel prüfen.")
        }
        item.undoPending = nil
        try save(item)
    }

    func publish(_ value: Receipt, folder: Folder, name: String) throws -> Receipt {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.hasPrefix("."), clean.utf8.count < 235,
            !clean.contains("/"), !clean.contains(":"), !clean.contains("\0"),
            value.stage == .review, value.expected == nil || value.expected == value.pages
        else {
            throw Problem(L("Bitte Dateinamen und Seitenzahl prüfen."))
        }
        guard let expected = value.derivativeHash, try Self.digest(file(value.id, "original.pdf")) == value.hash
        else {
            throw Problem(L("Original oder Vorschau wurde verändert. Bitte erneut importieren."))
        }
        let filename = clean.lowercased().hasSuffix(".pdf") ? clean : clean + ".pdf"
        return try AnchoredPublication.withDestination(folder) { destination in
            try destination.withCopy(of: file(value.id, "searchable.pdf"), hash: expected) { copy in
                var item = value
                item.name = clean
                item.folderID = folder.id
                item.outputHash = expected
                return try commitFiling(item, restoring: value, to: destination, copy: copy, filename: filename)
            }
        }
    }

    private func commitFiling(
        _ prepared: Receipt, restoring previous: Receipt, to destination: AnchoredPublication,
        copy: AnchoredPublication.StagedCopy, filename: String
    ) throws -> Receipt {
        var item = prepared
        item.exported = destination.path.appendingPathComponent(filename)
        item.outputIdentity = copy.identity
        item.outputDirectoryIdentity = destination.identity
        item.filedAt = Date()
        item.pendingRename = true
        try save(item)
        do {
            try destination.commit(copy, as: filename)
        } catch {
            try save(previous)
            throw error
        }
        item.stage = .filed
        item.issue = nil
        do {
            try destination.confirm(copy, named: filename)
            return try indexName(item)
        } catch {
            // The archive copy exists. Keep the saved intent for recovery and never requeue this publication.
            item.issue = L("Datei abgelegt. Status konnte nicht gesichert werden. Bitte ScanDrop neu starten.")
            return item
        }
    }
}
