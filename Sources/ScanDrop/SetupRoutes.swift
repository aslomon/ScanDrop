import ScanCore
import SwiftUI

struct DestinationActions: View {
    let desk: Desk
    @Binding var creating: Bool

    var body: some View {
        HStack(spacing: 12) {
            Button(L("Neuer Ordner …"), systemImage: "folder.badge.plus") { creating = true }
                .buttonStyle(.borderedProminent)
            Button(L("Bestehenden wählen …")) { _ = desk.addFolder() }
                .buttonStyle(.bordered)
        }
    }
}

struct SetupRoutes: View {
    let desk: Desk
    @State private var creating = false

    private var ruleSummary: String {
        if desk.preferences.learnedFiling == true {
            return L("Lernen aktiv · %lld bestätigte Beispiele", LearnedFiling.exampleCount(desk.preferences))
        }
        let active = desk.activeRules
        let rules = (desk.preferences.automaticRules ?? []).filter { active.contains($0.folderID) }
        guard let rule = rules.first, let target = desk.preferences.folders.first(where: { $0.id == rule.folderID })
        else { return L("Zum Beispiel Rechnungen der Stadtwerke automatisch ablegen.") }
        let count = rules.count > 1 ? "  ·  +\(rules.count - 1)" : ""
        return L("„%@“ + „%@“ → %@%@", rule.issuer, rule.documentType, target.location.lastPathComponent, count)
    }

    private var scannerSummary: String {
        let discovery = desk.discovery
        if let profile = desk.preferences.scanner {
            return L("%@  ·  Eingang „%@“", profile.name, desk.preferences.inbox.lastPathComponent)
        }
        if let device = discovery.devices.first { return "\(device.name)  ·  \(device.transport)" }
        if let registered = discovery.registrations.first { return L("%@  ·  In ScanSnap Home registriert", registered.model) }
        return L("Automatisch erkennen oder Marke und Modell auswählen.")
    }

    var body: some View {
        VStack(spacing: 0) {
            route(L("Scanner"), symbol: "scanner", detail: scannerSummary, page: .scanner)
            Divider().padding(.leading, 52)
            destinations
            Divider().padding(.leading, 52)
            route(L("Ablageregeln"), symbol: "wand.and.stars", detail: ruleSummary, page: .automation)
        }
        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 12))
        .sheet(isPresented: $creating) { DestinationCreator(desk: desk) { _ in } }
    }

    private var destinations: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(L("Zielordner"), systemImage: "folder.fill").labelStyle(RouteLabel())
                Spacer()
                Button(L("Verwalten")) { desk.settings(.folders) }.buttonStyle(.link)
            }
            ForEach(desk.preferences.folders.prefix(3)) { folder in
                Button {
                    desk.reveal(folder.location)
                } label: {
                    HStack {
                        Text(folder.location.lastPathComponent).lineLimit(1)
                        Text(folder.location.deletingLastPathComponent().path).foregroundStyle(.secondary)
                            .font(.caption).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.help(L("Im Finder zeigen")).buttonStyle(.plain).padding(.leading, 36)
            }
            if desk.preferences.folders.count > 3 {
                Button(L("Alle %lld Zielordner", desk.preferences.folders.count)) { desk.settings(.folders) }
                    .buttonStyle(.link).padding(.leading, 36)
            }
            DestinationActions(desk: desk, creating: $creating).padding(.leading, 36)
        }.padding(16)
    }

    private func route(_ title: String, symbol: String, detail: String, page: SettingsPage) -> some View {
        Button {
            desk.settings(page)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 24).font(.title2).foregroundStyle(Color.scan)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(detail).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }.padding(16).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

private struct RouteLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon.frame(width: 24).font(.title2).foregroundStyle(Color.scan)
            configuration.title.font(.headline)
        }
    }
}
