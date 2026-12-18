import ScanCore
import SwiftUI

enum ModelRole {
    case summary, search

    var title: String {
        switch self {
        case .summary: L("Zusammenfassungen")
        case .search: L("Inhaltliche Suche")
        }
    }

    var description: String {
        switch self {
        case .summary: L("Fasst den erkannten Dokumenttext kurz zusammen.")
        case .search: L("Findet passende Dokumente auch mit anderen Wörtern.")
        }
    }

    var identifierLabel: String {
        switch self {
        case .summary: L("Modell-ID für Zusammenfassungen")
        case .search: L("Modell-ID für inhaltliche Suche")
        }
    }

    var directModels: [LocalDirectModel] {
        self == .search ? Preferences.rankedSearch : [.liquid, .qwenLarge, .qwen, .qwenSmall]
    }

    func displayName(_ id: String) -> String {
        if id == Preferences.adaptive { return L("Automatisch") }
        if id.isEmpty { return L("Aus") }
        return LocalDirectModel(rawValue: id)?.name ?? id
    }
}

struct ModelServerCatalog {
    let summary: [String]
    let search: [String]
    let unclassified: [String]

    var isEmpty: Bool { summary.isEmpty && search.isEmpty && unclassified.isEmpty }

    func modelIDs(for role: ModelRole) -> [String] {
        switch role {
        case .summary: summary + unclassified
        case .search: search + unclassified
        }
    }
}

struct ModelSettingsPicker: View {
    let role: ModelRole
    @Binding var selection: String
    let saved: String
    let directModels: [LocalDirectModel]
    let serverModels: ModelServerCatalog?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker(role.title, selection: $selection) {
                Text(L("Aus")).tag("")
                ForEach(choices, id: \.self) { id in
                    Text(choiceTitle(id)).tag(id)
                }
            }
            .pickerStyle(.menu)
            Text(role.description).foregroundStyle(.secondary)
            if let detail { Text(detail).foregroundStyle(.secondary) }
            if saved != selection {
                Text(L("Gespeichert: %@", role.displayName(saved)))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var choices: [String] {
        let local = role.directModels.filter { directModels.contains($0) }.map(\.id)
        let server = Set(serverModels?.modelIDs(for: role) ?? [])
            .subtracting(LocalDirectModel.allCases.map(\.id)).sorted()
        let known = (role == .summary ? [Preferences.adaptive] : []) + local + server.filter { $0 != Preferences.adaptive }
        let savedOrEdited = [saved, selection].filter { !$0.isEmpty && !known.contains($0) }
        return known + Array(Set(savedOrEdited)).sorted()
    }

    private func choiceTitle(_ id: String) -> String {
        if id == Preferences.adaptive { return L("Automatisch") }
        if let model = LocalDirectModel(rawValue: id) { return L("%@ · Direkt auf dem Mac", model.name) }
        return id
    }

    private var detail: String? {
        guard !selection.isEmpty else { return nil }
        if selection == Preferences.adaptive {
            if let current = Preferences.automaticModel(using: LocalModelCapacity()) {
                return L("Aktuell %@ · nach RAM und freiem Speicher", current.name)
            }
            return L("Lade ein empfohlenes Textmodell und prüfe die Laufzeit.")
        }
        if let model = LocalDirectModel(rawValue: selection) {
            if model.isEmbedding != (role == .search) { return L("Modell für diese Aufgabe ungeeignet") }
            return directModels.contains(model)
                ? L("%@ · Datei und Laufzeit gefunden", model.name)
                : L("%@ · Modell oder Laufzeit fehlt", model.name)
        }
        guard let serverModels else { return L("Lokaler Server · Modell noch nicht bestätigt") }
        if serverModels.unclassified.contains(selection) {
            return L("Lokaler Server · Modelltyp noch nicht bestätigt")
        }
        return serverModels.modelIDs(for: role).contains(selection)
            ? L("Lokaler Server · In der Modellliste gefunden")
            : L("Lokaler Server · Modell für diese Aufgabe nicht bestätigt")
    }
}
