import ScanCore
import AppKit

extension Desk {
    var menuSymbol: String {
        if watchError != nil || error != nil { return "exclamationmark.triangle" }
        if paused { return "pause.circle" }
        return busy ? "doc.badge.clock" : "doc.viewfinder"
    }

    var recent: [Receipt] {
        var latest: [Receipt] = []
        for item in items where item.stage == .filed && item.exported != nil {
            let position = latest.firstIndex { ($0.filedAt ?? $0.received) < (item.filedAt ?? item.received) } ?? latest.count
            if position < 3 {
                latest.insert(item, at: position)
                if latest.count > 3 { latest.removeLast() }
            }
        }
        return latest
    }

    var nextReview: Receipt? { items.first(where: { $0.isPending }) }

    func advanceReview() {
        if let next = nextReview ?? matched.first { choose(next.id) } else { navigate(.overview) }
    }

    func settings(_ page: SettingsPage) {
        settingsPage = page
        navigate(.settings)
    }

    func openReceipt(_ item: Receipt) {
        documentParent = section == .all ? .all : .overview
        if section != .all { navigate(.document) }
        section = .document
        choose(item.id)
    }

    func reveal(_ folder: URL) {
        if !NSWorkspace.shared.open(folder) {
            error = L("Ordner nicht erreichbar. Prüfe den Speicherort in den Einstellungen.")
        }
    }

    // Navigation only. External calls cannot read documents, import files, grant access or change settings.
    func route(_ url: URL) {
        guard url.scheme == "scandrop", url.user == nil, url.password == nil, url.port == nil,
            url.query == nil, url.fragment == nil, url.path.isEmpty
        else { return }
        switch url.host {
        case "overview": navigate(.overview)
        case "review": navigate(pending > 0 ? .inbox : .overview)
        case "history": navigate(.all)
        case "folders": settings(.folders)
        case "scanner": settings(.scanner)
        case "rules": settings(.automation)
        case "models": settings(.models)
        case "system": settings(.system)
        default: return
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}

extension Desk {
    var activeRules: Set<String> {
        Set((preferences.automaticRules ?? []).map(\.folderID)).intersection(preferences.folders.map(\.id))
    }
}
