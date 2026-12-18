import ScanCore
import SwiftUI

struct LocalModelSettingsCatalog: View {
    let preferences: Preferences
    let select: (LocalDirectModel) -> Void
    let capacity: LocalModelCapacity
    let installed: [LocalDirectModel]
    let download: LocalDirectModel?
    let progress: Double
    let failure: String?
    let refresh: () -> Void
    let start: (LocalDirectModel) -> Void
    let cancel: () -> Void

    var body: some View {
        Section {
            LabeledContent {
                Button(L("Aktualisieren"), action: refresh)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("%@ Arbeitsspeicher · %@", memory(capacity.memory), freeSpace))
                    Text(capacity.runtime ?? L("Laufzeit fehlt · llama.cpp installieren"))
                        .foregroundStyle(.secondary)
                }
            }
            if let download { transferRow(download) }
            if let failure { Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
        } footer: {
            Text(L("RAM-Empfehlungen sind Richtwerte. Die Modellgewichte kommen von Hugging Face."))
        }
        Section(L("Dokumentfelder")) {
            catalog([.graniteVision], recommended: capacity.fits(.graniteVision) ? .graniteVision : nil)
        }
        Section(L("Zusammenfassungen")) {
            catalog(ModelRole.summary.directModels, recommended: recommendation(.summary))
        }
        Section {
            catalog(ModelRole.search.directModels, recommended: recommendation(.search))
        } header: {
            Text(L("Inhaltliche Suche"))
        } footer: {
            Text(L("Die inhaltliche Suche nutzt Dokumente, die mit dem ausgewählten Modell verarbeitet wurden."))
        }
    }

    private func recommendation(_ role: ModelRole) -> LocalDirectModel? {
        let models = role == .summary ? Preferences.rankedSummaries(using: capacity) : Preferences.rankedSearch
        return models.first(where: { capacity.fits($0) })
    }

    private func catalog(_ models: [LocalDirectModel], recommended: LocalDirectModel?) -> some View {
        ForEach(models) { model in
            LabeledContent {
                if installed.contains(model) {
                    installedStatus(model)
                } else {
                    Button(L("Laden")) { start(model) }
                        .accessibilityLabel(L("%@ laden", model.name))
                        .disabled(download != nil || !capacity.hasSpace(for: model))
                }
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.name).fontWeight(.medium)
                    Text(model.capability).foregroundStyle(.secondary)
                    Text(L("%@ · ab %@ RAM", bytes(model.downloadBytes), memory(model.suggestedMemory)))
                        .foregroundStyle(.secondary)
                    if !installed.contains(model) && !capacity.hasSpace(for: model) {
                        Label(L("Nicht genug freier Speicher"), systemImage: "externaldrive.badge.exclamationmark")
                            .foregroundStyle(.orange)
                    } else if model == recommended {
                        Label(L("Für diesen Mac empfohlen"), systemImage: "checkmark.seal")
                            .foregroundStyle(Color.scan)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
        }
    }

    private func installedStatus(_ model: LocalDirectModel) -> some View {
        let active =
            model == .graniteVision
            ? preferences.autoFields == true
            : model.id == (model.isEmbedding ? preferences.embedding : preferences.resolved.model)
        return VStack(alignment: .trailing, spacing: 6) {
            Label(active ? L("Aktiv") : L("Installiert"), systemImage: active ? "checkmark.circle.fill" : "checkmark.circle")
                .foregroundStyle(active ? Color.scan : Color.secondary)
            if !active && model != .graniteVision && capacity.runtime != nil {
                Button(L("Verwenden")) { select(model) }
                    .accessibilityLabel(L("%@ verwenden", model.name))
            }
        }
    }

    private func transferRow(_ model: LocalDirectModel) -> some View {
        LabeledContent {
            Button(L("Abbrechen"), action: cancel)
        } label: {
            ProgressView(value: progress) {
                Text(progress < 1 ? L("%@ wird geladen …", model.name) : L("%@ wird geprüft …", model.name))
            }
        }
    }

    private var freeSpace: String { capacity.disk.map { L("%@ frei", bytes($0)) } ?? L("Freier Speicher unbekannt") }

    private func bytes(_ value: Int64) -> String {
        value.formatted(.byteCount(style: .decimal).locale(AppLanguage.locale))
    }

    private func memory(_ value: Int64) -> String {
        let gibibytes = value / 1_073_741_824
        return L("%lld GB", gibibytes)
    }
}

private extension LocalDirectModel {
    var capability: String {
        switch self {
        case .graniteVision: L("Rechnungen und Formulare aus dem Seitenbild · GGUF Dezember 2026")
        case .liquid: L("Kompaktes Textmodell · Oktober 2026")
        case .embeddingGemma: L("Mehrsprachige Textsuche · Oktober 2026")
        case .qwenSmall: L("Experimentell · kann Belegstellen verfehlen")
        case .qwen: L("Ausgewogen · für typische Dokumente")
        case .qwenLarge: L("Mehr Kapazität für komplexe Texte")
        case .nomic: L("Platzsparend · vor allem für Englisch")
        case .qwenEmbedding: L("Mehrsprachige Suche · auch Deutsch")
        }
    }
}
