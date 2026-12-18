import AppKit
import ScanCore
import SwiftUI

struct FolderDiscoverySheet: View {
    let desk: Desk
    @Environment(\.dismiss) private var dismiss
    @State private var scope: URL?
    @State private var result: FolderDiscoveryResult?
    @State private var selection: DiscoveredFolder?
    @State private var added = Set<URL>()
    @State private var detail = ""
    @State private var issue: String?
    @State private var lastAdded: String?
    @State private var scan: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                FolderSettingsIcon(symbol: "magnifyingglass")
                Text(L("Vorhandene Ablageordner finden"))
                    .font(.system(size: 24, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            scopeControls
            if scan != nil {
                ProgressView(L("Ordner werden lokal gesucht …")).controlSize(.small)
            } else if let result {
                results(result)
            }
            if let issue {
                Label(issue, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let lastAdded {
                Label(L("„%@“ als Ablageziel gespeichert.", lastAdded), systemImage: "checkmark.circle.fill")
                    .font(.caption).foregroundStyle(Color.scan)
            }
            Divider()
            footer
        }
        .padding(24)
        .frame(width: 548)
        .onDisappear { scan?.cancel() }
    }

    private var scopeControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(
                scope.map { L("Suchbereich: %@", $0.path(percentEncoded: false)) }
                    ?? L("Suchbereich: Benutzerordner, Dokumente, iCloud Drive und lokale Cloud-Ordner wie Dropbox.")
            )
            .fontWeight(.medium)
            .lineLimit(2).truncationMode(.middle)
            .help(scope?.path(percentEncoded: false) ?? "")
            Text(
                L("ScanDrop prüft nur Ordner- und PDF-Dateinamen. Es öffnet keine PDFs, lädt nichts herunter und sendet nichts.")
            )
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button(L("Anderen Suchordner wählen …"), action: chooseScope)
                if scope != nil {
                    Button(L("Benutzerordner verwenden")) { changeScope(nil) }
                }
            }
            .buttonStyle(.link)
            .disabled(scan != nil)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 12))
    }

    @ViewBuilder private func results(_ result: FolderDiscoveryResult) -> some View {
        let available = result.folders.filter { !added.contains($0.id) }
        if available.isEmpty {
            Text(
                result.folders.isEmpty
                    ? L("Keine passenden Ordner gefunden.") : L("Alle Vorschläge aus dieser Suche wurden geprüft."))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    let topics = available.reduce(into: [DiscoveryTopic?]()) { topics, folder in
                        if !topics.contains(folder.topic) { topics.append(folder.topic) }
                    }
                    ForEach(topics, id: \.self) { topic in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(topic?.description ?? L("Weitere PDF-Ordner"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .accessibilityAddTraits(.isHeader)
                                .padding(.leading, 8)
                            ForEach(available.filter { $0.topic == topic }, content: suggestionRow)
                        }
                    }
                }
            }
            .frame(maxHeight: 224)
        }
        if result.limited || result.inaccessible {
            resultsNotice(result)
        }
        if let selection { confirmation(selection) }
    }

    private func resultsNotice(_ result: FolderDiscoveryResult) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if result.limited {
                Text(L("Die Suche wurde begrenzt. Wähle für eine gezieltere Suche einen kleineren Ordner."))
            }
            if result.inaccessible {
                Text(L("Einige Ordner waren nicht verfügbar. macOS kann den Zugriff auf geschützte Ordner begrenzen."))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func suggestionRow(_ candidate: DiscoveredFolder) -> some View {
        let selected = candidate.id == selection?.id
        return Button {
            selection = selected ? nil : candidate
            detail = candidate.topic?.description ?? ""
            issue = nil
            lastAdded = nil
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "folder")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color.scan)
                    .frame(width: 22)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(candidate.location.lastPathComponent).fontWeight(.semibold)
                    Text(parentPath(candidate.location)).truncationMode(.middle)
                        .font(.caption).foregroundStyle(.secondary)
                    Text(candidate.explanation).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .padding(8)
            .background(selected ? Color.scan.opacity(0.13) : .clear, in: .rect(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(candidate.location.path(percentEncoded: false))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func parentPath(_ location: URL) -> String {
        let path = location.deletingLastPathComponent().path(percentEncoded: false)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }

    private func confirmation(_ candidate: DiscoveredFolder) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("„%@“ als Ablageziel übernehmen?", candidate.location.lastPathComponent))
                .fontWeight(.medium)
            TextField(
                L("Beschreibung für Ablagevorschläge"),
                text: $detail,
                prompt: Text(L("Welche Dokumente gehören hierher?"))
            )
            .textFieldStyle(.roundedBorder)
            if trimmedDetail.count > 500 {
                Text(L("Bitte die Beschreibung auf 500 Zeichen kürzen."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var trimmedDetail: String { detail.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var footer: some View {
        HStack {
            Button(L("Schließen")) { dismiss() }.keyboardShortcut(.cancelAction)
            Spacer()
            if scan != nil {
                Button(L("Suche abbrechen")) { scan?.cancel() }
            } else if selection != nil {
                Button(L("Als Ablageziel übernehmen"), action: approve)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmedDetail.count > 500)
            } else {
                Button(result == nil ? L("Ordner suchen") : L("Erneut suchen"), action: startSearch)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func approve() {
        guard let selection else { return }
        guard FolderDiscovery.isCurrent(selection, home: FileManager.default.homeDirectoryForCurrentUser) else {
            issue = L("Zielordner nicht erreichbar oder geändert.")
            return
        }
        guard desk.registerDestination(selection.location, detail: trimmedDetail) != nil else {
            issue = desk.error ?? L("Der Zielordner konnte nicht gespeichert werden.")
            return
        }
        added.insert(selection.id)
        lastAdded = selection.location.lastPathComponent
        self.selection = nil
        detail = ""
        issue = nil
    }

    private func startSearch() {
        guard scan == nil else { return }
        result = nil
        selection = nil
        lastAdded = nil
        issue = nil
        let home = FileManager.default.homeDirectoryForCurrentUser
        let requested = scope
        let excluded =
            [
                desk.store.root, desk.preferences.inbox, desk.localInbox, InboxBoundary.direct,
            ] + [desk.preferences.originalArchive].compactMap { $0 } + desk.preferences.folders.map(\.location)
        scan = Task {
            defer { scan = nil }
            do {
                let found = try await FolderDiscovery.search(home: home, selected: requested, excluded: excluded)
                try Task.checkCancellation()
                result = found
            } catch is CancellationError {
                return
            } catch {
                issue = L("Die Ordnersuche konnte nicht abgeschlossen werden.")
            }
        }
    }

    private func chooseScope() {
        let chooser = NSOpenPanel()
        chooser.canChooseFiles = false
        chooser.canChooseDirectories = true
        chooser.canCreateDirectories = false
        chooser.resolvesAliases = false
        chooser.directoryURL = scope
        chooser.prompt = L("Suchordner auswählen")
        guard chooser.runModal() == .OK, let url = chooser.url else { return }
        changeScope(url)
    }

    private func changeScope(_ url: URL?) {
        scope = url
        result = nil
        selection = nil
        lastAdded = nil
        issue = nil
    }

}

private extension DiscoveredFolder {
    var explanation: String {
        let pdfs = pdfCount == 1 ? L("1 lokale PDF-Datei") : L("%lld lokale PDF-Dateien", pdfCount)
        switch evidence {
        case .matchingNames: return L("Passende Ordner- und PDF-Namen · %@", pdfs)
        case .folderName: return L("Passender Ordnername · %@", pdfs)
        case .fileNames: return L("Passende PDF-Namen · %@", pdfs)
        case .pdfs: return pdfs
        }
    }
}

private extension DiscoveryTopic {
    var description: String {
        switch self {
        case .invoices: L("Rechnungen und Belege")
        case .taxes: L("Steuerunterlagen")
        case .insurance: L("Versicherungsunterlagen")
        case .contracts: L("Verträge")
        case .finances: L("Bank- und Finanzunterlagen")
        case .home: L("Wohnen")
        case .health: L("Gesundheit")
        case .official: L("Amtliche Dokumente")
        case .documents: L("Allgemeine Dokumente")
        }
    }
}
