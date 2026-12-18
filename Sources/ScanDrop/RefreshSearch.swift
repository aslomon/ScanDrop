import Foundation
import Observation
import ScanCore
import SwiftUI

@Observable @MainActor
final class SearchRefresh {
    private enum State {
        case idle, running, finished, stopped
    }

    private var state: State = .idle
    private(set) var previousModel: String?
    private(set) var lastIssue: String?
    @ObservationIgnored private var task: Task<Void, Never>?
    private(set) var processed = 0
    private(set) var total = 0
    private(set) var updated = 0

    var running: Bool { state == .running }
    var skipped: Int { processed - updated }

    var result: String? {
        switch state {
        case .idle, .running: nil
        case .finished: L("Suchindex aktualisiert: %lld von %lld Scans.", updated, total)
        case .stopped: L("Aktualisierung beendet: %lld von %lld Scans.", updated, total)
        }
    }

    func model(in desk: Desk) -> LocalDirectModel? {
        guard desk.models.capacity.runtime != nil else { return nil }
        return desk.models.directModels.first { $0.id == desk.preferences.embedding && $0.isEmbedding }
    }

    func needsRefresh(_ item: Receipt, model: LocalDirectModel) -> Bool {
        (item.stage == .review || item.stage == .filed) && item.pages > 0 && item.embedding != model.id
    }

    func start(in desk: Desk) {
        guard !running, !desk.filing, !desk.libraryIncomplete,
            let model = model(in: desk), LocalAI.directModels.contains(model.id)
        else { return }
        let ids = desk.items.filter { needsRefresh($0, model: model) }.map(\.id)
        guard !ids.isEmpty else { return }
        previousModel = model.id
        lastIssue = nil
        processed = 0
        updated = 0
        total = ids.count
        state = .running
        let ai = desk.preferences.ai
        task = Task { await run(ids, model: model, ai: ai, desk: desk) }
    }

    func cancel() {
        task?.cancel()
    }

    private func run(_ ids: [String], model: LocalDirectModel, ai: LocalAI, desk: Desk) async {
        defer { task = nil }
        for id in ids {
            await Task.yield()
            guard canContinue(in: desk, model: model) else {
                state = .stopped
                return
            }
            do {
                if try await refresh(id, model: model, ai: ai, desk: desk) {
                    updated += 1
                }
            } catch {
                lastIssue = error.localizedDescription
                guard canContinue(in: desk, model: model) else {
                    state = .stopped
                    return
                }
            }
            processed += 1
        }
        state = .finished
    }

    private func canContinue(in desk: Desk, model: LocalDirectModel) -> Bool {
        !Task.isCancelled && model.id == desk.preferences.embedding
    }

    private func refresh(_ id: String, model: LocalDirectModel, ai: LocalAI, desk: Desk) async throws -> Bool {
        guard !desk.filing, let item = desk.items.first(where: { $0.id == id }),
            needsRefresh(item, model: model), desk.analyzing.insert(id).inserted
        else { return false }
        defer { desk.analyzing.remove(id) }

        let store = desk.store
        let pages = try await Task.detached(priority: .utility) { try store.pages(id) }.value
        guard canContinue(in: desk, model: model) else { throw CancellationError() }
        guard pages.count == item.pages, (1...1_000).contains(pages.count) else { return false }
        let vectors = try await ai.embedPages(pages, fallback: item.name)
        guard canContinue(in: desk, model: model) else { throw CancellationError() }
        guard vectors.count == pages.count,
            let dimension = vectors.first?.count, (1...4_096).contains(dimension),
            vectors.allSatisfy({ $0.count == dimension }),
            var current = desk.items.first(where: { $0.id == id }),
            needsRefresh(current, model: model), current.pages == item.pages,
            current.derivativeHash == item.derivativeHash, current.name == item.name
        else { return false }

        // Publish the receipt's search marker only after SQLite commits the complete document.
        try store.index.replace(id: id, title: current.name, pages: pages, vectors: vectors, vectorModel: model.id)
        current.embedding = model.id
        try desk.replace(current)
        return true
    }
}

struct RefreshSearch: View {
    let desk: Desk

    var body: some View {
        let refresh = desk.searchRefresh
        LabeledContent {
            if refresh.running {
                Button(L("Abbrechen"), action: refresh.cancel)
            } else {
                Button(L("Suchindex aktualisieren")) { refresh.start(in: desk) }
                    .disabled(!canStart)
            }
        } label: {
            Label(L("Vorhandene Scans"), systemImage: "doc.text.magnifyingglass")
        }
        if refresh.running {
            ProgressView(value: Double(refresh.processed), total: Double(refresh.total)) {
                Text(L("%lld von %lld Scans bearbeitet", refresh.processed, refresh.total))
                    .monospacedDigit()
            }
        } else if refresh.previousModel == desk.preferences.embedding, let result = refresh.result {
            Text(result).foregroundStyle(.secondary)
        }
        if refresh.previousModel == desk.preferences.embedding, refresh.skipped > 0 {
            if let issue = refresh.lastIssue { Text(issue).foregroundStyle(.secondary) }
            Label(
                L("%lld Scans konnten nicht aktualisiert werden. Du kannst es erneut versuchen.", refresh.skipped),
                systemImage: "exclamationmark.triangle"
            )
            .foregroundStyle(.secondary)
        }
        Text(help).foregroundStyle(.secondary)
    }

    private var canStart: Bool {
        guard !desk.filing, !desk.libraryIncomplete, let model = desk.searchRefresh.model(in: desk) else { return false }
        return desk.items.contains { desk.searchRefresh.needsRefresh($0, model: model) }
    }

    private var help: String {
        if desk.libraryIncomplete {
            return L("Die Bibliothek konnte nicht vollständig geladen werden.")
        }
        if let model = desk.searchRefresh.model(in: desk) {
            return L("Erneuert die inhaltliche Suche mit %@ auf diesem Mac. Die PDFs bleiben erhalten.", model.name)
        }
        return L("Speichere zuerst ein installiertes direktes Suchmodell mit verfügbarer Laufzeit.")
    }
}
