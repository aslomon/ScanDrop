import ScanCore
import SwiftUI

struct FilingRecord: Codable, Sendable {
    let output: URL
    let date: Date
    let reason: String
    let reversed: Date

    init(item: Receipt, url: URL) {
        output = url
        date = item.filedAt ?? item.received
        reason = item.reasonCode
        reversed = Date()
    }

    static func explanation(_ reason: String) -> String {
        switch reason {
        case "learned": return L("Automatisch · bestätigte Beispiele")
        case "suggestion": return L("Vorschlag bestätigt")
        case "rule": return L("Automatisch · Ablageregel")
        case "manual": return L("Manuell ausgewählt")
        default: return reason.hasPrefix("rule:") ? L("Regel: %@", String(reason.dropFirst(5))) : L("Manuell")
        }
    }
}

extension Receipt {
    var reasonCode: String { filingReason ?? (usedRule == true ? "rule" : "manual") }
    var filingExplanation: String { FilingRecord.explanation(reasonCode) }
}

struct FilingJournal: View {
    let item: Receipt

    var body: some View {
        Section(L("Ablageverlauf")) {
            LabeledContent(L("Empfangen"), value: timestamp(item.received))
            if let archive = item.archivedOriginal {
                Button(L("Original im Archiv zeigen")) {
                    NSWorkspace.shared.activateFileViewerSelecting([archive])
                }
            }
            if let output = item.exported, let date = item.filedAt {
                entry(output, item.filingExplanation, date)
            } else if item.stage == .review {
                Text(item.suspectedRepeat ? L("Mögliches Duplikat") : L("Zu prüfen")).foregroundStyle(.secondary)
            }
            ForEach((item.previousFilings ?? []).reversed(), id: \.reversed) { prior in
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Zurückgenommen am %@", timestamp(prior.reversed))).foregroundStyle(.secondary)
                    entry(prior.output, FilingRecord.explanation(prior.reason), prior.date)
                }
            }
        }
    }

    private func entry(_ output: URL, _ reason: String, _ date: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(reason).fontWeight(.medium)
            Text(timestamp(date)).font(.caption).foregroundStyle(.secondary)
            Text(output.path(percentEncoded: false)).textSelection(.enabled).font(.caption)
        }
    }

    private func timestamp(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(AppLanguage.locale))
    }
}

extension Desk {
    func automaticChoice(for item: Receipt) throws -> (folder: Folder, reason: String)? {
        let inWatcher =
            item.fromInbox == true
            && preferences.inbox.standardizedFileURL.path == item.source.deletingLastPathComponent().standardizedFileURL.path
        guard inWatcher || item.fromScanner == true, !filing, !libraryIncomplete, item.stage == .review,
            !item.suspectedRepeat, item.issue == nil, item.archiveIssue == nil, item.setupCheck != true, item.setAside != true,
            item.expected == nil || item.expected == item.pages,
            preferences.automaticRules?.isEmpty == false || preferences.learnedFiling == true
        else { return nil }
        let first = try store.pages(item.id).first ?? ""
        guard !first.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let matches = FilingRule.matchingRules(first: first, settings: preferences)
        if let rule = matches.first {
            guard inWatcher, Set(matches.map(\.folderID)).count == 1,
                let folder = preferences.folders.first(where: { $0.id == rule.folderID })
            else { return nil }
            return (folder, "rule:\(rule.issuer) · \(rule.documentType)")
        }
        guard preferences.learnedFiling == true,
            let folder = LearnedFiling.match(item, settings: preferences, firstPage: first)
        else { return nil }
        return (folder, "learned")
    }

    func learn(_ item: Receipt, folderID: String) throws {
        let first = String((try store.pages(item.id).first ?? "").prefix(1200))
        change { config in
            guard let idx = config.folders.firstIndex(where: { $0.id == folderID }) else { return }
            config.folders[idx].examples[item.id] = item.sample
            guard !first.isEmpty else { return }
            var examples = config.folders[idx].learnedExamples ?? [:]
            examples[item.id] = first
            config.folders[idx].learnedExamples = examples
        }
    }
}
