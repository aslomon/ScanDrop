import ScanCore
import SwiftUI

struct AISettings: View {
    let desk: Desk
    @State private var port: String
    @State private var model: String
    @State private var embedding: String
    let catalog: Bool
    private var library: ModelLibrary { desk.models }
    private var capacity: LocalModelCapacity { library.capacity }
    private var directModels: [LocalDirectModel] { library.directModels }
    @State private var request: CheckRequest?
    @State private var serverStatus: ServerStatus = .unchecked

    init(desk: Desk, catalog: Bool) {
        self.catalog = catalog
        self.desk = desk
        _port = State(initialValue: String(desk.preferences.port))
        _model = State(initialValue: desk.preferences.model)
        _embedding = State(initialValue: desk.preferences.embedding)
    }

    var body: some View {
        if catalog {
            LocalModelSettingsCatalog(
                preferences: desk.preferences, select: chooseInstalled, capacity: capacity, installed: directModels,
                download: library.download, progress: library.downloadProgress,
                failure: library.downloadFailure, refresh: library.refreshModels, start: library.startDownload,
                cancel: library.cancelDownload
            ).task { library.refreshModels() }
        } else {
            modelSection.task { library.refreshModels() }
            if !hasChanges || desk.searchRefresh.running {
                Section { RefreshSearch(desk: desk) }
            }
            server
        }
    }

    private func chooseInstalled(_ option: LocalDirectModel) {
        guard option.isInstalled, capacity.runtime != nil, option != .graniteVision else { return }
        desk.change {
            if option.isEmbedding { $0.embedding = option.id } else { $0.model = option.id }
        }
        if option.isEmbedding { embedding = desk.preferences.embedding } else { model = desk.preferences.model }
    }

    private var server: some View {
        serverSection
            .task(id: request) {
                if let request { await checkServer(request) }
            }
            .onChange(of: parsedPort) { _, _ in
                request = nil
                serverStatus = .unchecked
            }
    }

    private var modelSection: some View {
        Section {
            ModelSettingsPicker(
                role: .summary, selection: $model, saved: desk.preferences.model,
                directModels: capacity.runtime == nil ? [] : directModels, serverModels: serverStatus.catalog)
            ModelSettingsPicker(
                role: .search, selection: $embedding, saved: desk.preferences.embedding,
                directModels: capacity.runtime == nil ? [] : directModels, serverModels: serverStatus.catalog)
            LabeledContent {
                Button(L("Speichern"), action: save)
                    .disabled(!hasChanges || parsedPort == nil)
            } label: {
                Label(
                    hasChanges ? L("Ungespeicherte Änderungen") : L("Auswahl gespeichert"),
                    systemImage: hasChanges ? "circle.dashed" : "checkmark.circle")
            }
        } header: {
            Text(L("Lokale Modelle"))
        } footer: {
            Text(L("Texterkennung und Stichwortsuche funktionieren auch ohne Modelle."))
        }
    }

    private var serverSection: some View {
        Section {
            LabeledContent(L("Adresse")) {
                HStack(spacing: 4) {
                    Text("127.0.0.1:").monospacedDigit().foregroundStyle(.secondary)
                    TextField(L("Port"), text: $port)
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .frame(width: 72)
                        .accessibilityLabel(L("Serverport"))
                }
            }
            if parsedPort == nil {
                Text(L("Gib einen Port zwischen 1 und 65535 ein.")).foregroundStyle(.secondary)
            } else if parsedPort != desk.preferences.port {
                Text(L("Gespeicherter Port: %d", desk.preferences.port)).foregroundStyle(.secondary)
            }
            LabeledContent {
                Button(L("Server prüfen"), action: startCheck)
                    .disabled(parsedPort == nil || serverStatus.isChecking)
            } label: {
                HStack(spacing: 8) {
                    if serverStatus.isChecking { ProgressView().controlSize(.small) }
                    Text(serverStatus.message).fixedSize(horizontal: false, vertical: true)
                }
            }
            serverHelp
        } header: {
            Text(L("Lokale API · LM Studio oder Ollama"))
        }
    }

    private var serverHelp: some View {
        DisclosureGroup(L("Server einrichten")) {
            Text(
                L(
                    "Lade in LM Studio ein Modell herunter. Starte unter „Developer“ den lokalen Server. Lass Netzwerkzugriff und LM Link ausgeschaltet. Übernimm den Port, prüfe den Server und wähle oben ein Modell aus."
                )
            )
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 8)
            Text(
                L(
                    "Für Ollama verwende den Port deines lokalen Servers, meist 11434. Die Modellfunktion wird bei der Verwendung geprüft."
                )
            )
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            DisclosureGroup(L("Modell-IDs manuell eingeben")) {
                TextField(ModelRole.summary.identifierLabel, text: $model)
                TextField(ModelRole.search.identifierLabel, text: $embedding)
            }
        }
    }

    private var parsedPort: Int? {
        guard let number = Int(port.trimmingCharacters(in: .whitespacesAndNewlines)),
            (1...65_535).contains(number)
        else { return nil }
        return number
    }

    private var hasChanges: Bool {
        parsedPort != desk.preferences.port || model != desk.preferences.model || embedding != desk.preferences.embedding
    }

    private func save() {
        guard let number = parsedPort else { return }
        let chat = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let search = embedding.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ![chat, search].contains(where: { $0.lowercased().hasPrefix("sk-") }) else {
            desk.error = L("Prüfe Modell und Textauszug.")
            return
        }
        desk.change {
            $0.port = number
            $0.model = chat
            $0.embedding = search
        }
        guard desk.preferences.port == number, desk.preferences.model == chat, desk.preferences.embedding == search
        else { return }
        port = String(number)
        model = chat
        embedding = search
    }

    private func startCheck() {
        guard let number = parsedPort else { return }
        serverStatus = .checking
        request = CheckRequest(port: number)
    }

    private func checkServer(_ check: CheckRequest) async {
        let localAI = LocalAI(port: check.port, model: "", embeddingModel: "")
        do {
            let models = try await localAI.serverModels()
            guard !Task.isCancelled, request == check, parsedPort == check.port else { return }
            serverStatus = .checked(
                ModelServerCatalog(
                    summary: models.summary, search: models.search, unclassified: models.unclassified))
        } catch {
            guard !Task.isCancelled, request == check, parsedPort == check.port else { return }
            serverStatus = .failed(error.localizedDescription)
        }
    }

    private struct CheckRequest: Equatable {
        let id = UUID()
        let port: Int
    }

    private enum ServerStatus {
        case unchecked, checking, checked(ModelServerCatalog), failed(String)

        var isChecking: Bool {
            if case .checking = self { return true }
            return false
        }

        var catalog: ModelServerCatalog? {
            guard case .checked(let models) = self else { return nil }
            return models
        }

        var message: String {
            switch self {
            case .unchecked: L("Server noch nicht geprüft")
            case .checking: L("Modellliste wird geprüft …")
            case .checked(let models):
                models.isEmpty
                    ? L("Server geprüft · Keine lokalen Modelle gefunden")
                    : L("Server geprüft · Lokale Modellliste gefunden")
            case .failed(let reason): L("Serverprüfung fehlgeschlagen: %@", reason)
            }
        }
    }
}
