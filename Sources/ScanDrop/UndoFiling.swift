import Foundation
import ScanCore

extension Receipt {
    func verifyOutputDirectory() throws {
        guard let outputDirectoryIdentity, let exported else { return }
        try OriginalArchiveDirectory.openDirectory(exported.deletingLastPathComponent()) { descriptor in
            var info = stat()
            guard fstat(descriptor, &info) == 0, OriginalArchiveIdentity(info) == outputDirectoryIdentity else {
                throw Problem(L("Zielordner nicht erreichbar oder geändert."))
            }
        }
    }

    mutating func clearPublication() {
        outputDirectoryIdentity = nil
        outputIdentity = nil
        usedRule = nil
        filingReason = nil
        nameDecision = nil
        stage = .review
        filedAt = nil
        exported = nil
        outputHash = nil
        folderID = nil
        undoPending = nil
        pendingRename = nil
    }
}

extension Library {
    // Replayable after a crash. Persist the policy correction before clearing the undo intent.
    func completeUndo(_ item: Receipt, url: URL) throws -> Receipt {
        var settings = try loadSettings()
        if item.filingReason == "learned" {
            settings.learnedFiling = false
        } else if item.usedRule == true {
            let first = try pages(item.id).first ?? ""
            let matches = FilingRule.matchingRules(first: first, settings: settings)
            let ids = Set(matches.filter { $0.folderID == item.folderID }.map(\.id))
            settings.automaticRules?.removeAll { ids.contains($0.id) }
        }
        for index in settings.folders.indices {
            settings.folders[index].examples.removeValue(forKey: item.id)
            settings.folders[index].learnedExamples?.removeValue(forKey: item.id)
        }
        try save(settings)
        var restored = item
        restored.previousFilings = (item.previousFilings ?? []) + [FilingRecord(item: item, url: url)]
        restored.clearPublication()
        try save(restored)
        return restored
    }
}

extension Desk {
    func undo(_ requested: Receipt) {
        guard let item = current, item.id == requested.id, item.stage == .filed, let url = item.exported,
            let hash = item.outputHash, !filing, !analyzing.contains(item.id)
        else { return }
        do {
            try item.verifyOutputDirectory()
            guard url.resolvingSymlinksInPath().path == url.path,
                try Library.identity(url) == item.outputIdentity, try Library.digest(url) == hash,
                try Library.digest(store.file(item.id, "original.pdf")) == item.hash,
                try Library.digest(store.file(item.id, "searchable.pdf")) == hash
            else { throw Problem(L("Die abgelegte Datei wurde verändert. Sie bleibt unangetastet.")) }
            var intent = item
            intent.undoPending = true
            try store.save(intent)
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                let restored = try store.completeUndo(intent, url: url)
                preferences = try store.loadSettings()
                display(restored)
                navigate(.inbox)
                choose(item.id)
            } catch {
                libraryIncomplete = true
                throw error
            }
        } catch { self.error = error.localizedDescription }
    }
}
