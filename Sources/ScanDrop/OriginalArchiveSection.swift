import AppKit
import Darwin
import ScanCore
import SwiftUI

struct OriginalArchiveSection: View {
    let desk: Desk

    var body: some View {
        Section {
            HStack(spacing: 12) {
                FolderSettingsIcon(symbol: "archivebox")
                VStack(alignment: .leading, spacing: 4) {
                    if let folder = desk.preferences.originalArchive {
                        Text(folder.lastPathComponent).fontWeight(.semibold)
                            .lineLimit(1).truncationMode(.middle)
                            .help(folder.path(percentEncoded: false))
                        Text(folder.deletingLastPathComponent().path(percentEncoded: false))
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    } else {
                        Text(L("Kein Archivordner gewählt")).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                archiveActions
            }
            .padding(.vertical, 4)
        } header: {
            Text(L("Originalarchiv"))
        } footer: {
            Text(
                L(
                    "Optionaler Speicherort für unveränderte Originalkopien neuer Scans. Durchsuchbare PDFs kommen in die Zielordner."
                )
            )
        }
    }

    @ViewBuilder private var archiveActions: some View {
        if let folder = desk.preferences.originalArchive {
            Menu {
                Button(L("Im Finder zeigen"), systemImage: "arrow.up.right") { reveal(folder) }
                Button(L("Archivordner ändern …"), action: choose).disabled(desk.busy)
                Button(L("Originalarchiv deaktivieren"), role: .destructive, action: disable).disabled(desk.busy)
            } label: {
                Label(L("Weitere Aktionen"), systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        } else {
            Button(L("Archivordner wählen …"), action: choose)
                .disabled(desk.busy)
                .fixedSize()
        }
    }

    private func choose() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = true
        picker.resolvesAliases = false
        picker.directoryURL = desk.preferences.originalArchive
        picker.prompt = L("Als Originalarchiv verwenden")
        picker.message = L("Wähle einen eigenen lokalen Ordner für neue Originalkopien.")
        guard picker.runModal() == .OK, let url = picker.url, !desk.busy else { return }
        let folder = url
        do {
            let identity = try OriginalArchiveDirectory.use(folder, protected: desk.archiveProtectedFolders) { _, identity in
                identity
            }
            desk.change {
                $0.originalArchive = folder
                $0.originalArchiveIdentity = identity
            }
        } catch { desk.error = error.localizedDescription }
    }

    private func disable() {
        guard !desk.busy else { return }
        desk.change {
            $0.originalArchive = nil
            $0.originalArchiveIdentity = nil
        }
    }

    private func reveal(_ folder: URL) {
        do {
            guard let identity = desk.preferences.originalArchiveIdentity else { throw OriginalArchiveDirectory.unavailable }
            try OriginalArchiveDirectory.use(folder, protected: desk.archiveProtectedFolders, expecting: identity) { _, _ in
                revealFolder(folder, desk: desk)
            }
        } catch { desk.error = error.localizedDescription }
    }
}

extension Desk {
    fileprivate var archiveProtectedFolders: [URL] {
        [preferences.inbox, store.root] + preferences.folders.map(\.location)
    }

    func retryArchive(_ id: String) async {
        guard !filing, !analyzing.contains(id), let item = items.first(where: { $0.id == id }),
            item.archiveIssue != nil, item.stage == .review
        else { return }
        filing = true
        defer { filing = false }
        let updated = await archiveOriginal(item)
        do { try replace(updated) } catch { self.error = error.localizedDescription }
    }

    func archiveOriginal(_ captured: Receipt) async -> Receipt {
        guard captured.setupCheck != true, captured.archivedOriginal == nil, let folder = preferences.originalArchive else {
            return captured
        }
        var result = captured
        do {
            guard let identity = preferences.originalArchiveIdentity else { throw OriginalArchiveDirectory.unavailable }
            guard UUID(uuidString: captured.id) != nil, let expectedHash = captured.hash else {
                throw OriginalArchive.invalidOriginal
            }
            let archive = OriginalArchive(folder: folder, identity: identity, protected: archiveProtectedFolders)
            guard let canonicalRoot = realpath(store.root.path, nil) else { throw OriginalArchive.invalidOriginal }
            defer { free(canonicalRoot) }
            let source = URL(fileURLWithPath: String(cString: canonicalRoot), isDirectory: true).appending(path: "receipts")
                .appending(path: captured.id).appending(path: "original.pdf")
            result.archiveIssue = nil
            result.archivedOriginal = try await Task.detached(priority: .utility) {
                try archive.copy(source, receiptID: captured.id, expectedHash: expectedHash)
            }.value
        } catch {
            let message = L("Originalarchiv: %@", error.localizedDescription)
            result.archiveIssue = message
            result.stage = .review
        }
        return result
    }
}
