import SwiftUI
import ScanCore

struct AskLibrary: View {
    let desk: Desk
    @Environment(\.dismiss) private var dismiss
    @State private var question = ""
    @State private var answer: GroundedAnswer?
    @State private var status: String?
    @State private var work: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(L("Bibliothek fragen"), systemImage: "text.bubble")
                .font(.system(size: 24, weight: .semibold))
            Text(L("Suche nach einer konkreten Angabe. ScanDrop zeigt dir die passenden Textstellen mit Seite und Dokument."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField(L("Wie hoch ist der Gesamtbetrag von Rechnung 000417?"), text: $question)
                    .textFieldStyle(.roundedBorder)
                    .disabled(work != nil)
                    .onChange(of: question) {
                        answer = nil; status = nil
                    }
                Button(L("Fragen")) { ask() }
                    .buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                    .disabled(
                        work != nil || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || question.utf8.count > 600 || desk.preferences.resolved.model.isEmpty)
            }.controlSize(.large)
            if let answer {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(answer.citations.indices, id: \.self) { i in
                            let hit = answer.citations[i]
                            VStack(alignment: .leading, spacing: 6) {
                                Text(hit.excerpt).textSelection(.enabled).font(.body)
                                Button(L("%@ · Seite %lld", hit.title, hit.page)) {
                                    desk.documentParent = .all
                                    desk.navigate(.document)
                                    desk.choose(hit.id)
                                    desk.searchPage = hit.page
                                    dismiss()
                                }.buttonStyle(.link)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            Divider()
                        }
                    }
                }.frame(height: 180)
            }
            if desk.preferences.resolved.model.isEmpty {
                Button(L("Lokales Sprachmodell in den Einstellungen wählen …")) {
                    desk.settingsPage = .models
                    desk.navigate(.settings)
                    dismiss()
                }
            } else if let status {
                HStack {
                    if work != nil { ProgressView().controlSize(.small) }
                    Text(status).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Text(L("Quelle ist der erkannte Text. Prüfe wichtige Angaben im Original."))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(work == nil ? L("Schließen") : L("Abbrechen")) {
                    work?.cancel(); dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24).frame(width: 580)
        .onDisappear { work?.cancel() }
    }

    private func ask() {
        let config = desk.preferences.resolved
        let question = question
        let index = desk.store.index
        answer = nil
        status = L("Dokumente durchsuchen …")
        work = Task {
            defer { work = nil }
            do {
                let semantic = !config.embedding.isEmpty && desk.items.contains { $0.embedding == config.embedding }
                let vector = semantic ? try await config.ai.embedQuery(question) : nil
                let hits = try await Task.detached {
                    try index.search(question, vector: vector, limit: 12, vectorModel: config.embedding)
                }.value
                try Task.checkCancellation()
                status = L("Textstellen lokal prüfen …")
                answer = try await config.ai.answer(question: question, passages: hits)
                status = answer == nil ? L("Keine ausreichend belegte Antwort gefunden.") : nil
            } catch { status = error.localizedDescription }
        }
    }
}
