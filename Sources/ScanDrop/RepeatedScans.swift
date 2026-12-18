import CryptoKit
import ScanCore
import SwiftUI

extension Receipt {
    var fingerprints: Set<String> { Set([hash, derivativeHash, outputHash].compactMap { $0 }) }
    var awaitingAction: Bool { stage != .filed && setAside != true }
}

extension Library {
    // Match incoming bytes only against a verified retained PDF within this library.
    func existingCopy(of staging: URL, among existing: [Receipt]) throws -> Receipt? {
        let hash = try Self.digest(staging)
        guard let prior = existing.first(where: { $0.pages > 0 && $0.fingerprints.contains(hash) }) else { return nil }
        let source = file(prior.id, prior.hash == hash ? "original.pdf" : "searchable.pdf")
        guard try Self.digest(source) == hash else {
            throw Problem(L("Die gespeicherte PDF stimmt nicht mehr überein. Bitte Original prüfen."))
        }
        return prior
    }

    private func textDigest(_ pages: [String]) -> String? {
        var digest = SHA256()
        var hasText = false
        for page in pages {
            let text = page.precomposedStringWithCanonicalMapping.lowercased()
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !text.isEmpty { hasText = true }
            digest.update(data: Data("\(text.utf8.count):".utf8))
            digest.update(data: Data(text.utf8))
        }
        return hasText ? digest.finalize().map { String(format: "%02x", $0) }.joined() : nil
    }

    func classify(_ item: inout Receipt, pages: [String], existing: [Receipt]) {
        item.textHash = textDigest(pages)
        for previous in existing where previous.id != item.id && previous.pages > 0 {
            if let hash = item.hash, previous.fingerprints.contains(hash) {
                item.duplicate = previous.name
                return
            }
            guard let text = item.textHash, previous.pages == pages.count else { continue }
            do {
                let prior = try previous.textHash ?? textDigest(self.pages(previous.id))
                if prior == text {
                    item.sameTextAs = previous.name
                    return
                }
            } catch {
                item.issue = L("Ein früherer Scan war nicht lesbar. Bitte die Zuordnung prüfen.")
            }
        }
        item.similarTo = ScanTextSample.match(item, among: existing)
    }
}

extension Desk {
    var knownStamps: Set<String> { Set(items.map(\.stamp)).union(repeats.map(\.stamp)) }

    func knownReceipt(stamp: String) -> Receipt? {
        if let item = items.first(where: { $0.stamp == stamp }) { return item }
        guard let id = repeats.first(where: { $0.stamp == stamp })?.repeatOf else { return nil }
        return items.first { $0.id == id }
    }

    func recordRepeat(_ arrival: Receipt) throws {
        try store.save(arrival)
        repeats.insert(arrival, at: 0)
        items.removeAll { $0.id == arrival.id }
        if selected == arrival.id { navigate(.overview) }
    }

    func publicationBlock(_ item: Receipt) -> String? {
        if preferences.originalArchive != nil, let issue = item.archiveIssue { return issue }
        if libraryIncomplete { return L("Bibliothek unvollständig. Bitte beschädigte Einträge vor der Ablage prüfen.") }
        if let prior = items.first(where: {
            $0.id != item.id && $0.stage == .filed && !$0.fingerprints.isDisjoint(with: item.fingerprints)
        }) {
            return L("Bereits als „%@“ abgelegt. Es wird keine zweite Datei erstellt.", prior.name)
        }
        return nil
    }

    @discardableResult
    func setAsideFromPanel(_ id: String) -> Bool {
        guard !filing, !analyzing.contains(id), var item = items.first(where: { $0.id == id }),
            item.stage == .review, item.setAside != true
        else { return false }
        item.setAside = true
        do {
            try replace(item)
            if selected == id, section == .inbox { advanceReview() }
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func toggleSetAside(_ id: String) {
        guard !filing, !analyzing.contains(id), var item = current, item.id == id, item.stage == .review
        else { return }
        item.setAside = item.setAside != true
        do {
            try replace(item)
            if item.setAside == true { navigate(.overview) }
        } catch { self.error = error.localizedDescription }
    }

    func finishCapture(_ captured: Receipt) async throws -> Receipt {
        var result = captured
        if captured.archiveIssue == nil, let message = publicationBlock(captured) { result.issue = message }
        if let choice = try automaticChoice(for: result) {
            let folder = choice.folder
            result.filingReason = choice.reason
            result.nameDecision = preferences.names.enabled ? preferences.names.suggest(result) : nil
            filing = true
            defer { filing = false }
            let library = store
            result.usedRule = true
            let ready = result
            do {
                let done = try await Task.detached {
                    try library.publish(ready, folder: folder, name: ready.nameDecision?.stem ?? ready.name)
                }.value
                display(done)
                if let issue = done.issue { error = issue }
                return done
            } catch {
                result.nameDecision = nil
                result.filingReason = nil
                result.usedRule = nil
                result.issue = L("Automatische Ablage angehalten: %@", error.localizedDescription)
            }
        }
        try replace(result)
        return result
    }
}

struct RepeatNotice: View {
    let desk: Desk
    let present: () -> Void
    var body: some View {
        if let repeatScan = desk.repeats.first, repeatScan.received >= (desk.items.first?.received ?? .distantPast),
            let original = desk.items.first(where: { $0.id == repeatScan.repeatOf })
        {
            Button {
                desk.openReceipt(original)
                present()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "doc.on.doc").foregroundStyle(Color.scan)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L("Duplikat erkannt · keine zweite Ablage")).fontWeight(.medium)
                        Text(L("„%@“ ist identisch mit „%@“.", repeatScan.name, original.name)).foregroundStyle(.secondary)
                            .font(.caption).lineLimit(2)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(L("Ersten Scan öffnen"))
        }
    }
}
