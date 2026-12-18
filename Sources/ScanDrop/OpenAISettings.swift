import CryptoKit
import ScanCore
import Security
import SwiftUI

struct OpenAIResult: Codable, Sendable {
    let model: String
    let analysis: Analysis
    let sent: Date
}

@MainActor @Observable
final class OpenAISession {
    private(set) var models: [String] = []
    private(set) var client: OpenAIClient?
    var checking = false

    func connect(_ key: String, save: Bool, library: Library) async throws {
        checking = true
        defer { checking = false }
        let api = try OpenAIClient(token: key)
        let names = try await api.models()
        try Task.checkCancellation()
        if save { try ModelKey(library: library).save(key) }
        client = api
        models = names
    }

    func disconnect() {
        client = nil
        models.removeAll()
    }
}

private struct ModelKey {
    let library: Library
    private var query: [String: Any] {
        let digest = SHA256.hash(data: Data(library.root.standardizedFileURL.path.utf8))
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "local.scandrop.desktop.openai",
            kSecAttrAccount as String: Data(digest).base64EncodedString(),
            kSecAttrSynchronizable as String: false,
        ]
    }
    func save(_ value: String) throws {
        let update = [kSecValueData as String: Data(value.utf8)]
        let result = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if result == errSecItemNotFound {
            try check(SecItemAdd(query.merging(update) { _, rhs in rhs } as CFDictionary, nil))
        } else {
            try check(result)
        }
    }
    func load() throws -> String {
        var request = query
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        try check(SecItemCopyMatching(request as CFDictionary, &item))
        guard let data = item as? Data, let key = String(data: data, encoding: .utf8) else {
            throw Problem(L("Schlüssel nicht lesbar."))
        }
        return key
    }
    func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }
    private func check(_ status: OSStatus) throws {
        if status == errSecItemNotFound { throw Problem(L("Kein API-Schlüssel im Schlüsselbund.")) }
        guard status == errSecSuccess else { throw Problem(L("Schlüsselbund nicht verfügbar (%d).", status)) }
    }
}

struct OpenAISettings: View {
    let desk: Desk
    @State private var key = ""
    @State private var save = false
    @State private var draft = ""
    @State private var issue: String?
    @State private var confirmRemoval = false
    private var session: OpenAISession { desk.openAI }
    private var vault: ModelKey { ModelKey(library: desk.store) }

    var body: some View {
        Section {
            Label(session.client == nil ? L("Nicht verbunden") : L("Verbunden"), systemImage: "cloud")
                .foregroundStyle(Color.scan)
            if session.client == nil { setup } else { selection }
            if let issue { Text(issue).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            Button(L("Schlüssel aus Schlüsselbund entfernen …")) { confirmRemoval = true }
                .disabled(session.checking)
                .confirmationDialog(L("Gespeicherten API-Schlüssel entfernen?"), isPresented: $confirmRemoval) {
                    Button(L("Entfernen"), role: .destructive) {
                        do {
                            try vault.remove()
                            session.disconnect()
                            issue = nil
                            key = ""
                        } catch { issue = error.localizedDescription }
                    }
                }
        } header: {
            Text("OpenAI API")
        } footer: {
            Text(L("Nur auf Wunsch unter „Details“ pro Seite. Automatische Analyse, OCR und Suche bleiben lokal."))
        }
    }

    @ViewBuilder private var setup: some View {
        SecureField(L("API-Schlüssel"), text: $key, prompt: Text("sk-…"))
            .textContentType(.password)
            .autocorrectionDisabled()
            .disabled(session.checking)
        Toggle(L("Im macOS-Schlüsselbund sichern"), isOn: $save).disabled(session.checking)
        HStack {
            Button(L("Verbinden"), action: { connect(usingSavedKey: false) })
                .buttonStyle(.borderedProminent).disabled(key.isEmpty)
            Button(L("Aus Schlüsselbund verbinden")) { connect(usingSavedKey: true) }
            if session.checking { ProgressView().controlSize(.small) }
        }.disabled(session.checking)
        Text(L("Beim Verbinden fragt ScanDrop nur die Modellliste bei OpenAI ab."))
            .foregroundStyle(.secondary)
    }

    @ViewBuilder private var selection: some View {
        Picker(
            L("Modell"),
            selection: Binding(
                get: { desk.preferences.openAIModel ?? "" },
                set: { value in desk.change { $0.openAIModel = value } }
            )
        ) {
            Text(L("Modell wählen")).tag("")
            let saved = desk.preferences.openAIModel ?? ""
            if !saved.isEmpty && !session.models.contains(saved) { Text(saved).tag(saved) }
            ForEach(session.models, id: \.self) { Text($0).tag($0) }
        }
        DisclosureGroup(L("Modell-ID selbst eingeben")) {
            HStack {
                TextField(L("Modell-ID"), text: $draft, prompt: Text("gpt-…"))
                Button(L("Speichern")) {
                    guard OpenAIClient.isTextCandidate(draft) else { return }
                    desk.change { $0.openAIModel = draft }
                    draft = ""
                }.disabled(!OpenAIClient.isTextCandidate(draft))
            }
        }
        Text(L("Das Modell muss strukturierte Antworten unterstützen. API-Nutzung kann Kosten verursachen."))
            .foregroundStyle(.secondary)
        Button(L("Trennen")) { session.disconnect() }
    }

    private func connect(usingSavedKey: Bool) {
        guard !session.checking else { return }
        issue = nil
        Task {
            do {
                let value = try usingSavedKey ? vault.load() : key
                try await session.connect(value, save: save && !usingSavedKey, library: desk.store)
                key = ""
            } catch { issue = error.localizedDescription }
        }
    }
}
