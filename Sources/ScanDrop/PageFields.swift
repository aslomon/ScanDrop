import Foundation
import ScanCore
import SwiftUI

struct PageFields: Sendable, Codable {
    let page: Int
    let values: [String: String]
    let confirmedText: Set<String>

    init(page: Int, candidates: [String: String], recognized: String) {
        self.page = page
        values = candidates
        let source = Self.normalize(recognized)
        confirmedText = Set(
            candidates.compactMap { key, value in
                let text = Self.normalize(value)
                return text.count >= 3 && source.contains(text) ? key : nil
            })
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    func filename(item: Receipt, preferences: NamingPreferences) -> String? {
        let baseline = preferences.suggest(item)
        var added = false
        let parts = baseline.parts.compactMap { part -> String? in
            if !part.value.isEmpty { return part.value }
            let key = part.field.rawValue
            guard [.sender, .recipient, .subject].contains(part.field), confirmedText.contains(key),
                let value = values[key], !NamingProposal.clean(value).isEmpty
            else { return nil }
            added = true
            return NamingProposal.clean(value)
        }
        let separator = [" – ", " - ", "_", " "].contains(preferences.separator) ? preferences.separator : " – "
        return added ? NamingProposal.limit(parts.joined(separator: separator), bytes: 224) : nil
    }
}

extension Desk {
    func extractFields(id: String, page: Int) async {
        guard !filing, let item = items.first(where: { $0.id == id }),
            item.stage == .review || item.stage == .filed, (1...max(1, item.pages)).contains(page),
            analyzing.insert(id).inserted
        else { return }
        defer { analyzing.remove(id) }
        let library = store
        do {
            let result = try await Task.detached(priority: .utility) {
                let pages = try library.pages(id)
                guard pages.indices.contains(page - 1) else { throw Problem(L("Seite nicht verfügbar.")) }
                let fields = try await GraniteVision.extract(pdf: library.file(id, "searchable.pdf"), page: page)
                return PageFields(page: page, candidates: fields, recognized: pages[page - 1])
            }.value
            guard var live = items.first(where: { $0.id == id }), live.derivativeHash == item.derivativeHash else { return }
            live.pageFields = result
            live.fieldIssue = nil
            try replace(live)
        } catch {
            guard var live = items.first(where: { $0.id == id }) else { return }
            live.fieldIssue = error.localizedDescription
            do { try replace(live) } catch { self.error = error.localizedDescription }
        }
    }
}

struct FieldSettings: View {
    let desk: Desk
    var body: some View {
        let ready = desk.models.directModels.contains(.graniteVision) && desk.models.capacity.runtime != nil
        Section {
            HStack(spacing: 12) {
                FolderSettingsIcon(symbol: "doc.viewfinder")
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Dokumentfelder")).fontWeight(.medium)
                    Text(LocalDirectModel.graniteVision.name).foregroundStyle(.secondary)
                }
                Spacer()
                Text(ready ? L("Installiert") : L("Im Modellkatalog laden")).foregroundStyle(.secondary)
            }
            if ready || desk.preferences.autoFields == true {
                Toggle(
                    L("Erste Textseite neuer Scans auswerten"),
                    isOn: Binding(
                        get: { desk.preferences.autoFields == true },
                        set: { value in desk.change { $0.autoFields = value } }
                    )
                ).disabled(!ready && desk.preferences.autoFields != true)
            }
        } footer: {
            Text(L("Liest Absender, Datum und Beträge aus dem Bild. Vorschläge stehen unter „Details“."))
        }
    }
}

struct FieldReview: View {
    let desk: Desk
    let item: Receipt
    @Binding var name: String
    let locked: Bool

    private var labels: [(String, String)] {
        [
            ("documentType", L("Dokumentart")), ("date", L("Datum")), ("sender", L("Absender")),
            ("recipient", L("Empfänger")), ("subject", L("Betreff")),
            ("documentNumber", L("Dokumentnummer")), ("amount", L("Gesamtbetrag")),
        ]
    }

    var body: some View {
        let ready = desk.models.directModels.contains(.graniteVision) && desk.models.capacity.runtime != nil
        if ready || item.pageFields != nil || item.fieldIssue != nil {
            Section {
                if let result = item.pageFields {
                    resultFields(result)
                }
                if let issue = item.fieldIssue { Text(issue).foregroundStyle(.red) }
                if ready {
                    Button(L("Felder auf Seite %lld erkennen", desk.searchPage)) {
                        Task { await desk.extractFields(id: item.id, page: desk.searchPage) }
                    }.disabled(locked)
                    if desk.analyzing.contains(item.id) { ProgressView().controlSize(.small) }
                }
            } header: {
                Text(LocalDirectModel.graniteVision.name)
            } footer: {
                Text(L("Häkchen markieren Texttreffer. Prüfe die Zuordnung im Original."))
            }
        }
    }

    @ViewBuilder private func resultFields(_ result: PageFields) -> some View {
        Text(L("Seite %lld von %lld", result.page, item.pages)).foregroundStyle(.secondary)
        if result.values.isEmpty { Text(L("Keine Felder erkannt.")) }
        ForEach(labels, id: \.0) { field in
            if let value = result.values[field.0] {
                LabeledContent(field.1) {
                    Text(value).textSelection(.enabled)
                    if result.confirmedText.contains(field.0) {
                        Image(systemName: "checkmark").foregroundStyle(Color.scan)
                    }
                }
            }
        }
        if item.stage == .review, let proposal = result.filename(item: item, preferences: desk.preferences.names) {
            Text(proposal + ".pdf").textSelection(.enabled)
            Button(L("Dateinamen ergänzen")) { name = proposal }.disabled(locked || name == proposal)
        }
    }
}
