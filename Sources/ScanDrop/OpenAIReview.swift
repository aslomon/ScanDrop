import ScanCore
import SwiftUI

struct OpenAIReview: View {
    let desk: Desk
    let item: Receipt
    @Binding var name: String
    let locked: Bool
    @State private var preview: PageRequest?

    var body: some View {
        if desk.openAI.client != nil || item.openAIResult != nil {
            Section("OpenAI") {
                if let result = item.openAIResult {
                    Text(result.model).foregroundStyle(.secondary)
                    Text(result.analysis.summary).textSelection(.enabled)
                    Text(result.analysis.facts.joined(separator: " · ")).font(.caption).textSelection(.enabled)
                    Text(L("Seite %lld von %lld", result.analysis.evidencePage, item.pages)).font(.caption)
                    if item.stage == .review {
                        Button(L("Titel übernehmen: %@", result.analysis.title)) {
                            name = result.analysis.title
                        }.disabled(locked)
                    }
                }
                if desk.openAI.client != nil {
                    let model = desk.preferences.openAIModel ?? ""
                    if OpenAIClient.isTextCandidate(model) {
                        Button(L("Aktuelle Seite mit OpenAI prüfen …")) { prepare(model) }.disabled(locked)
                    } else {
                        Text(L("Wähle unter „Modelle“ ein OpenAI-Textmodell."))
                    }
                }
            }
            .sheet(item: $preview) { proposal in
                SendPage(desk: desk, request: proposal)
            }
        }
    }

    private func prepare(_ model: String) {
        do {
            let pages = try desk.store.pages(item.id)
            guard pages.indices.contains(desk.searchPage - 1) else { throw Problem(L("Seite nicht verfügbar.")) }
            let source = pages[desk.searchPage - 1]
            let text = String(decoding: source.utf8.prefix(12_000), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "�")))
            guard !text.isEmpty else { throw Problem(L("Kein erkannter Text auf dieser Seite.")) }
            preview = PageRequest(id: item.id, model: model, page: desk.searchPage, text: text)
        } catch { desk.error = error.localizedDescription }
    }
}

private struct PageRequest: Identifiable {
    let id: String
    let model: String
    let page: Int
    let text: String
}

private struct SendPage: View {
    @Environment(\.dismiss) private var dismiss
    let desk: Desk
    let request: PageRequest
    @State private var sending = false
    @State private var issue: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(L("An OpenAI senden?"), systemImage: "cloud").font(.title2.weight(.semibold))
            Text(L("Seite %lld · %@", request.page, request.model))
            Text(L("OpenAI erhält diesen Auszug. ScanDrop speichert die Antwort lokal. Es können API-Kosten entstehen."))
                .foregroundStyle(.secondary)
            ScrollView {
                Text(request.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }.background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 12))
            if let issue { Text(issue).foregroundStyle(.red) }
            HStack {
                Button(L("Abbrechen")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if sending { ProgressView().controlSize(.small) }
                Button(L("Einmal senden")) { Task { await send() } }.buttonStyle(.borderedProminent)
            }.disabled(sending)
        }
        .padding(24).frame(width: 440, height: 390).interactiveDismissDisabled(sending)
    }

    private func send() async {
        guard !sending, !desk.filing, let client = desk.openAI.client,
            desk.items.contains(where: { $0.id == request.id }),
            desk.analyzing.insert(request.id).inserted
        else { issue = L("Zurzeit nicht verfügbar."); return }
        sending = true
        defer {
            desk.analyzing.remove(request.id)
            sending = false
        }
        do {
            let result = try await client.analyze(model: request.model, page: request.page, text: request.text)
            guard var live = desk.items.first(where: { $0.id == request.id }) else {
                throw Problem(L("Seite nicht verfügbar."))
            }
            live.openAIResult = OpenAIResult(model: request.model, analysis: result, sent: Date())
            try desk.replace(live)
            dismiss()
        } catch { issue = error.localizedDescription }
    }
}
