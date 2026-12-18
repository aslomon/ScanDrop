import ScanCore
import SwiftUI

extension Receipt {
    func sourcePage(at page: Int) -> Int? {
        guard let sourcePages, pages > 1, sourcePages.count == pages, (1...pages).contains(page),
            !sourcePages.elementsEqual(1...pages)
        else { return nil }
        let sourcePage = sourcePages[page - 1]
        return sourcePage > 0 && sourcePage <= pages ? sourcePage : nil
    }
}

struct ReaderHeader: View {
    let title: String
    let item: Receipt
    let editedName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 24, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text(item.stage == .review && !editedName.isEmpty ? editedName : item.name)
                .font(.body)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(item.name)
            if let mode = item.scanMode {
                Text(L("Scanart: %@", mode.title))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct ReaderDestination: View {
    let folders: [Folder]
    let folder: Folder?
    let isSuggestion: Bool
    @Binding var destination: String
    let createFolder: () -> Void
    let addFolder: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder")
                .font(.system(size: 19))
                .foregroundStyle(Color.scan)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(isSuggestion ? L("Vorgeschlagener Ordner") : L("Zielordner"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                if let folder {
                    Text(folder.location.lastPathComponent)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(folder.location.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(folder.location.path)
                } else {
                    Text(L("Ordner auswählen"))
                        .font(.headline)
                }
            }
            Spacer(minLength: 4)
            folderMenu
        }
        .padding(12)
        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 12))
    }

    private var folderMenu: some View {
        Menu(folder == nil ? L("Wählen") : L("Ändern")) {
            ForEach(folders) { candidate in
                Button {
                    destination = candidate.id
                } label: {
                    let title = folderTitle(candidate)
                    if candidate.id == destination {
                        Label(title, systemImage: "checkmark")
                    } else {
                        Text(title)
                    }
                }
            }
            if !folders.isEmpty { Divider() }
            Button(L("Neuer Ordner …"), action: createFolder)
            Button(L("Bestehenden wählen …"), action: addFolder)
        }
        .fixedSize()
        .accessibilityLabel(folder == nil ? L("Zielordner wählen") : L("Zielordner ändern"))
    }

    private func folderTitle(_ candidate: Folder) -> String {
        let name = candidate.location.lastPathComponent
        return folders.contains { $0.id != candidate.id && $0.location.lastPathComponent == name }
            ? candidate.location.path : name
    }
}

struct ReaderWarnings: View {
    let item: Receipt
    let mismatch: Bool
    let count: String
    let analyzing: Bool
    let openDetails: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if item.stage == .review {
                if item.previewPage > 1 {
                    Text(L("Text ab Seite %lld · Alle Seiten bleiben erhalten. Regeln prüfen nur Seite 1.", item.previewPage))
                        .foregroundStyle(.secondary)
                }
                if let duplicate = item.duplicate {
                    warning(L("Identischer Inhalt wie „%@“", duplicate), symbol: "doc.on.doc")
                }
                if let prior = item.sameTextAs {
                    warning(L("Gleicher Seitentext wie „%@“. Bitte vor dem Ablegen vergleichen.", prior), symbol: "doc.on.doc")
                }
                if let prior = item.similarTo {
                    warning(
                        L("Ähnlicher Text wie „%@“. Bitte vergleichen. Die automatische Ablage ist für diesen Scan aus.", prior),
                        symbol: "doc.on.doc")
                }
                if let issue = item.archiveIssue { warning(issue) }
                if let issue = item.issue {
                    warning(issue)
                }
                if mismatch {
                    Button(action: openDetails) {
                        warning(L("Seitenzahl prüfen · %lld erkannt", item.pages))
                    }
                    .buttonStyle(.borderless)
                } else if count.isEmpty {
                    Text(L("Vollständigkeit offen"))
                        .foregroundStyle(.secondary)
                }
            }
            if analyzing {
                ProgressView(L("Lokale Analyse läuft …"))
                    .controlSize(.small)
            }
            if let issue = item.aiIssue {
                warning(L("Lokale Analyse: %@", issue))
            }
            if item.pendingRename == true {
                warning(L("Titel im Suchindex ausstehend. Erneuter Versuch beim Start."))
            }
        }
        .font(.caption)
    }

    private func warning(_ text: String, symbol: String = "exclamationmark.triangle") -> some View {
        Label(text, systemImage: symbol)
            .foregroundStyle(.orange)
            .lineLimit(2)
            .help(text)
    }
}

struct ReaderDetails: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var desk: Desk
    let item: Receipt
    @Binding var name: String
    @Binding var count: String
    @Binding var showText: Bool
    let showEvidence: (Int) -> Void
    @State private var confirmUndo = false

    private var locked: Bool { desk.filing || desk.analyzing.contains(item.id) }
    private var aiEnabled: Bool { !desk.preferences.model.isEmpty || !desk.preferences.embedding.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("Details zum Scan"))
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(L("Fertig")) { dismiss() }
            }
            Form {
                FilingJournal(item: item)
                if item.stage == .review { filenameFields }
                FieldReview(desk: desk, item: item, name: $name, locked: locked)
                NamingDetails(desk: desk, item: item, name: $name, locked: locked)
                Section(L("Dokument")) {
                    if let mode = item.scanMode {
                        LabeledContent(L("Scanart"), value: mode.title)
                    }
                    if let embedded = item.embeddedPageCount, embedded >= 0, embedded <= item.pages {
                        LabeledContent(L("Textquelle")) {
                            Text(L("%lld mit PDF-Text · %lld mit OCR geprüft", embedded, item.pages - embedded))
                                .monospacedDigit()
                        }
                    }
                    if let sourcePage = item.sourcePage(at: desk.searchPage) {
                        LabeledContent(L("Position im Original"), value: L("Seite %lld von %lld", sourcePage, item.pages))
                            .monospacedDigit()
                    }
                    Toggle(L("Erkannten Text statt PDF anzeigen"), isOn: $showText)
                    Button(L("Original öffnen")) {
                        NSWorkspace.shared.open(desk.store.file(item.id, "original.pdf"))
                    }
                }
                if aiEnabled || item.analysis != nil { analysisFields }
                OpenAIReview(desk: desk, item: item, name: $name, locked: locked)
                if item.stage == .filed {
                    Section {
                        Button(L("Ablage rückgängig …")) {
                            confirmUndo = true
                        }
                        .disabled(locked)
                        .confirmationDialog(L("Ablage rückgängig machen?"), isPresented: $confirmUndo) {
                            Button(L("Kopie in den Papierkorb legen"), role: .destructive) {
                                dismiss()
                                desk.undo(item)
                            }
                        } message: {
                            Text(
                                item.filingReason == "learned"
                                    ? L("Die Originaldatei bleibt erhalten. Die gelernte Automatik wird pausiert.")
                                    : item.usedRule == true
                                        ? L("Das Original bleibt in ScanDrop. Die passende automatische Regel wird entfernt.")
                                        : L(
                                            "Das Original bleibt in ScanDrop. Die gelernte Zuordnung für diesen Scan wird entfernt."
                                        ))
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .padding(16)
        .frame(width: 460, height: 410)
    }

    private var filenameFields: some View {
        Section(L("Ablage")) {
            TextField(L("Dateiname"), text: $name)
            TextField(L("Erwartete Seiten"), text: $count, prompt: Text(L("Optional")))
                .help(L("Ohne Angabe bleibt die Vollständigkeit ungeprüft."))
        }
        .disabled(locked)
    }

    private var analysisFields: some View {
        Section(L("Lokale Analyse")) {
            if let model = item.model { LabeledContent(L("Zusammenfassungen"), value: ModelRole.summary.displayName(model)) }
            if let model = item.embedding { LabeledContent(L("Inhaltliche Suche"), value: ModelRole.search.displayName(model)) }
            if let analysis = item.analysis { insights(analysis) }
            if aiEnabled {
                if desk.analyzing.contains(item.id) {
                    ProgressView(L("Wird lokal analysiert …")).controlSize(.small)
                } else {
                    Button(L("Lokal analysieren")) { Task { await desk.enrich(item.id) } }
                        .disabled(locked)
                }
            }
        }
    }

    private func insights(_ analysis: Analysis) -> some View {
        Group {
            Text(
                analysis.quotedOnly == true
                    ? L("Wörtlicher OCR-Auszug · Bedingungen im Original prüfen") : L("KI-Vorschlag · Bitte am Beleg prüfen")
            ).font(.caption).foregroundStyle(.secondary)
            Text(analysis.summary).textSelection(.enabled)
            if !analysis.facts.isEmpty {
                Text(analysis.facts.joined(separator: " · ")).font(.caption).textSelection(.enabled)
            }
            if (1...max(1, item.pages)).contains(analysis.evidencePage), item.pages > 0 {
                Button(L("Beleg · Seite %lld", analysis.evidencePage)) {
                    showEvidence(analysis.evidencePage)
                    dismiss()
                }
                .buttonStyle(.link)
            }
            if item.stage == .review {
                Button(L("Titel übernehmen: %@", analysis.title)) { name = analysis.title }
                    .buttonStyle(.link)
                    .disabled(locked)
            }
        }
    }
}
