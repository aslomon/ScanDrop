import AppKit
import ScanCore
import UniformTypeIdentifiers

extension Desk {
    private func selectFolder(_ title: String, watchingInbox: Bool = false) -> URL? {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = true
        if watchingInbox {
            picker.message =
                L(
                    "Wähle einen eigenen Scan-Eingang. Auch bereits enthaltene PDFs werden verarbeitet. Aktive Regeln können sie sofort ablegen."
                )
        }
        picker.prompt = title
        guard picker.runModal() == .OK, let url = picker.url else { return nil }
        return url.resolvingSymlinksInPath().standardizedFileURL
    }

    private func intersects(_ first: URL, _ second: URL) -> Bool {
        let a = first.standardizedFileURL.pathComponents.map { $0.lowercased() }
        let b = second.standardizedFileURL.pathComponents.map { $0.lowercased() }
        return a.starts(with: b) || b.starts(with: a)
    }

    func addFolder() -> String? {
        guard let url = selectFolder(L("Als Ziel verwenden")) else { return nil }
        return registerDestination(url, detail: "")
    }

    func registerDestination(_ url: URL, detail: String) -> String? {
        guard url.isFileURL, detail.count <= 500, url.resolvingSymlinksInPath().path == url.standardizedFileURL.path,
            (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
            preferences.originalArchive.map({ intersects(url, $0) }) != true,
            !InboxBoundary.overlapsDirect(url), !intersects(url, preferences.inbox), !intersects(url, store.root)
        else {
            error = L("Wähle einen Zielordner außerhalb von Eingang und App-Daten.")
            return nil
        }
        if let folder = preferences.folders.first(where: { $0.location.path == url.path }) { return folder.id }
        var attributes = stat()
        guard lstat(url.path, &attributes) == 0, attributes.st_mode & S_IFMT == S_IFDIR else {
            error = L("Zielordner nicht erreichbar oder geändert.")
            return nil
        }
        let folder = Folder(location: url, detail: detail, identity: OriginalArchiveIdentity(attributes))
        change { $0.folders.append(folder) }
        return preferences.folders.first { $0.id == folder.id }?.id
    }

    func pickInbox() {
        guard let url = selectFolder(L("PDF-Eingang überwachen"), watchingInbox: true) else { return }
        useInbox(url)
    }

    var localInbox: URL { store.root.appending(path: "Inbox", directoryHint: .isDirectory) }

    func useInbox(_ url: URL) {
        guard url.isFileURL, url.resolvingSymlinksInPath().path == url.path,
            url.path == localInbox.path || !intersects(url, store.root),
            preferences.originalArchive.map({ intersects(url, $0) }) != true,
            !preferences.folders.contains(where: { intersects(url, $0.location) })
        else {
            error = L("Bitte einen eigenen Eingangsordner abseits der Archivziele wählen.")
            return
        }
        change { $0.inbox = url }
        candidates = [:]
        watchError = nil
    }

    func importPDFs() {
        let dialog = NSOpenPanel()
        dialog.allowedContentTypes = [.pdf]
        dialog.allowsMultipleSelection = true
        dialog.prompt = L("Importieren")
        guard dialog.runModal() == .OK else { return }
        ingest(dialog.urls)
    }

    func ingest(_ urls: [URL]) {
        navigate(.inbox)
        for url in urls {
            do {
                guard !intersects(url, store.root.appending(path: "receipts")) else {
                    throw Problem(L("Dokument liegt bereits in der Bibliothek."))
                }
                let input = try Intake(url)
                if let found = knownReceipt(stamp: input.stamp) {
                    documentParent = .overview
                    section = found.awaitingAction ? .inbox : .document
                    choose(found.id)
                } else {
                    section = .inbox
                    try enqueue(input)
                    choose(items.first?.id)
                }
            } catch { self.error = error.localizedDescription }
        }
    }

    func suggestion(_ item: Receipt) -> String? {
        let folders = preferences.folders
        return LocalFiling.suggest(
            text: item.sample,
            descriptions: Dictionary(
                uniqueKeysWithValues: folders.map {
                    ($0.id, $0.location.lastPathComponent + " " + $0.detail)
                }),
            examples: Dictionary(uniqueKeysWithValues: folders.map { ($0.id, Array($0.examples.values)) })
        )
    }

    func file(_ item: Receipt, folderID: String, name: String, remember: Bool) {
        guard current?.id == item.id else { return }
        publishConfirmed(item, folderID: folderID, name: name, remember: remember)
    }

    func publishConfirmed(_ item: Receipt, folderID: String, name: String, remember: Bool) {
        guard let folder = preferences.folders.first(where: { $0.id == folderID }),
            let live = items.first(where: { $0.id == item.id }), live.stage == .review, live.setAside != true,
            !analyzing.contains(item.id),
            !filing
        else { return }
        if let message = publicationBlock(live) { error = message; return }
        var approved = live
        approved.expected = item.expected
        let proposal = preferences.names.suggest(live)
        approved.nameDecision = preferences.names.enabled || proposal.stem == name ? proposal : nil
        approved.filingReason = suggestion(live) == folderID ? "suggestion" : "manual"
        let request = approved
        filing = true
        let library = store
        Task {
            defer { filing = false }
            do {
                let done = try await Task.detached {
                    try library.publish(request, folder: folder, name: name)
                }.value
                display(done)
                if let issue = done.issue { error = issue }
                if remember && !live.suspectedRepeat && live.issue == nil {
                    try learn(live, folderID: folderID)
                }
                if section == .inbox && selected == item.id { advanceReview() }
            } catch { self.error = error.localizedDescription }
        }
    }
}
