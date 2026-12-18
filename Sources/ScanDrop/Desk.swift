import AppKit
import Observation
import ScanCore
import UserNotifications

enum SectionID: String {
    case overview = "ScanDrop"
    case inbox = "Prüfen"
    case all = "Verlauf"
    case settings = "Einstellungen"
    case document = "Dokument"
}

@Observable @MainActor
final class Desk {
    let store: Library
    let alerts = ScanAlerts()
    let searchRefresh = SearchRefresh()
    let models = ModelLibrary()
    let openAI = OpenAISession()
    var showReceiptRequest: UUID?
    var items: [Receipt]
    var repeats: [Receipt]
    let notificationsEnabled: Bool
    var libraryIncomplete = false
    var preferences: Preferences
    var documentParent: SectionID = .all
    var section: SectionID = .overview
    var settingsPage: SettingsPage = .folders
    var selected: String?
    var error: String?
    var watchError: String?
    var busy = false
    var filing = false
    var analyzing: Set<String> = []
    var query = ""
    var hits: [SearchHit] = []
    var searchPage = 1
    var candidates: [URL: String] = [:]
    var started = false
    var paused = false
    let discovery = ScannerDiscovery()
    var inboxProbe: InboxProbe?
    var matched: [Receipt] {
        if !query.isEmpty {
            var emitted = Set<String>()
            let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
            let results = hits.compactMap { emitted.insert($0.id).inserted ? byID[$0.id] : nil }
            return results + items.filter { !emitted.contains($0.id) && $0.name.localizedCaseInsensitiveContains(query) }
        }
        switch section {
        case .inbox: return items.filter { $0.awaitingAction }
        case .all: return items.sorted { ($0.filedAt ?? $0.received) > ($1.filedAt ?? $1.received) }
        default: return items
        }
    }
    var current: Receipt? { items.first { $0.id == selected } }
    var pending: Int { items.filter(\.isPending).count }

    convenience init() throws { try self.init(library: Library()) }

    init(library: Library, notificationsEnabled: Bool = true) throws {
        self.notificationsEnabled = notificationsEnabled
        store = library
        let result = try library.load()
        preferences = try library.loadSettings()
        repeats = result.receipts.filter { $0.repeatOf != nil }
        items = result.receipts.filter { $0.repeatOf == nil }
        libraryIncomplete = result.unreadable > 0
        if result.unreadable > 0 {
            error = L(
                "%lld Einträge unklar. Ablage pausiert. Bitte Zielordner prüfen und ScanDrop neu starten.", result.unreadable)
        }
        selected = items.first { $0.awaitingAction }?.id
    }

    func choose(_ id: String?) {
        selected = id
        searchPage = hits.first { $0.id == id }?.page ?? current?.previewPage ?? 1
    }

    func navigate(_ destination: SectionID) {
        section = destination
        query = ""
        hits = []
        choose(destination == .inbox ? (items.first(where: { $0.isPending }) ?? matched.first)?.id : nil)
    }

    func change(_ update: (inout Preferences) -> Void) {
        var next = preferences
        update(&next)
        do {
            try store.save(next)
            preferences = next
        } catch { self.error = error.localizedDescription }
    }

    func replace(_ item: Receipt) throws {
        try store.save(item)
        display(item)
    }

    func display(_ item: Receipt) {
        if let position = items.firstIndex(where: { $0.id == item.id }) {
            items[position] = item
        } else {
            items.insert(item, at: 0)
        }
    }

    func start() {
        guard !started else { return }
        started = true
        discovery.start(includeNetwork: preferences.networkDiscovery == true)
        drain()
        Task {
            while !Task.isCancelled {
                if !paused { await reconcile() }
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
            }
        }
    }

    func reconcile() async {
        let url = preferences.inbox
        do {
            let found = try await Task.detached(priority: .utility) {
                let urls = try FileManager.default.contentsOfDirectory(
                    at: url, includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles])
                var files: [Intake] = []
                var skipped = 0
                for url in urls where url.pathExtension.lowercased() == "pdf" {
                    do { files.append(try Intake(url)) } catch { skipped += 1 }
                }
                return (files, skipped)
            }.value
            guard url == preferences.inbox, !paused else { return }
            watchError = found.1 == 0 ? nil : L("Übersprungen: %lld · Nicht lesbar oder nicht lokal.", found.1)
            let seen = knownStamps
            var next: [URL: String] = [:]
            for file in found.0 where !seen.contains(file.stamp) {
                if candidates[file.source] == file.stamp {
                    do { try enqueue(file, fromInbox: true) } catch { watchError = error.localizedDescription }
                } else {
                    next[file.source] = file.stamp
                }
            }
            candidates = next
        } catch { watchError = error.localizedDescription }
    }

    func enqueue(_ input: Intake, fromInbox: Bool = false, fromScanner: Bool = false) throws {
        guard !items.contains(where: { $0.stamp == input.stamp }), !repeats.contains(where: { $0.stamp == input.stamp }) else {
            return
        }
        var item = Receipt(
            name: input.source.deletingPathExtension().lastPathComponent,
            source: input.source, stamp: input.stamp, fromInbox: fromInbox)
        item.fromScanner = fromScanner
        item.scanMode = preferences.scanMode ?? .documents
        if fromInbox,
            preferences.testInbox?.standardizedFileURL.path == input.source.deletingLastPathComponent().standardizedFileURL.path
        {
            item.setupCheck = true
        }
        try replace(item)
        if item.setupCheck == true {
            inboxProbe?.receiptID = item.id
            // Clear only after persisting the receipt. An interrupted save can hold an extra PDF for review.
            change { $0.testInbox = nil }
        }
        if selected == nil, section == .inbox { choose(item.id) }
        drain()
    }

    func drain() {
        guard !busy, var item = items.last(where: { $0.stage == .waiting }) else { return }
        item.stage = .processing
        do { try replace(item) } catch { self.error = error.localizedDescription; return }
        busy = true
        Task { await process(item) }
    }

    private func process(_ item: Receipt) async {
        defer { busy = false; drain() }
        do {
            let library = store
            let existing = items
            let captured = try await Task.detached(priority: .utility) {
                try library.capture(item, existing: existing)
            }.value
            if captured.repeatOf != nil {
                try recordRepeat(captured)
                await alerts.arrival(captured, desk: self)
                return
            }
            let archived = await archiveOriginal(captured)
            let result = try await finishCapture(archived)
            if result.stage == .filed && section == .inbox && selected == item.id { advanceReview() }
            await alerts.arrival(result, desk: self)
            if preferences.autoAnalyze && result.issue == nil { await enrich(result.id) }
            if preferences.autoFields == true, result.issue == nil, result.setupCheck != true, !result.suspectedRepeat {
                await extractFields(id: result.id, page: result.previewPage)
            }
        } catch {
            var failed = item
            failed.stage = .failed
            failed.issue = error.localizedDescription
            do { try replace(failed) } catch { self.error = error.localizedDescription }
            await alerts.arrival(failed, desk: self)
        }
    }

    func retry(_ item: Receipt) {
        var next = item
        next.stage = .waiting
        next.issue = nil
        do { try replace(next); drain() } catch { self.error = error.localizedDescription }
    }

    func lookup() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            hits = []
            return
        }
        let settings = preferences
        let index = store.index
        do {
            try await Task.sleep(for: .milliseconds(260))
            let lexical = try await Task.detached { try index.search(text, vector: nil, limit: 50) }.value
            guard !Task.isCancelled else { return }
            hits = lexical
            // A numeric reference needs literal results. Nearby vectors can represent different invoices.
            if text.contains(where: \.isNumber) && !text.contains(where: \.isWhitespace) { return }

            guard !settings.embedding.isEmpty, items.contains(where: { $0.embedding == settings.embedding }) else { return }
            let vector = try await settings.ai.embedQuery(text)
            guard !Task.isCancelled else { return }
            let ranked = try await Task.detached {
                try index.search(text, vector: vector, limit: 50, vectorModel: settings.embedding)
            }.value
            guard !Task.isCancelled else { return }
            hits = ranked
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    func enrich(_ id: String) async {
        guard !filing, !analyzing.contains(id), let item = items.first(where: { $0.id == id }) else { return }
        let config = preferences.resolved
        analyzing.insert(id)
        defer { analyzing.remove(id) }
        do {
            let pages = try store.pages(id)
            var next = item
            if !item.suspectedRepeat && item.stage == .review {
                let prior = items
                next.similarTo = await Task.detached(priority: .utility) { ScanTextSample.match(item, among: prior) }.value
            }
            next.firstTextPage = pages.firstIndex { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map { $0 + 1 }
            if !config.model.isEmpty {
                do {
                    next.analysis = try await config.ai.analyze(pages: pages)
                    next.model = config.model
                    next.aiIssue = nil
                } catch { next.aiIssue = error.localizedDescription }
                try replace(next)
            }
            if !config.embedding.isEmpty {
                let vectors = try await config.ai.embedPages(pages, fallback: item.name)
                try store.index.replace(id: id, title: item.name, pages: pages, vectors: vectors, vectorModel: config.embedding)
                next.embedding = config.embedding
                try replace(next)
            }
        } catch { self.error = L("Lokale KI: ") + error.localizedDescription }
    }
}
