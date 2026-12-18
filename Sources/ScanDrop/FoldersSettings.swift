import ScanCore
import SwiftUI

struct FoldersSettings: View {
    let desk: Desk
    @State private var creating = false
    @State private var discovering = false

    var body: some View {
        Section {
            discoveryRow
            DestinationActions(desk: desk, creating: $creating)
        } header: {
            Text(L("Zielordner"))
        } footer: {
            Text(L("Hier landen deine fertigen PDFs. Den Eingang für neue Scans stellst du unter „Scanner“ ein."))
        }
        .sheet(isPresented: $creating) { DestinationCreator(desk: desk) { _ in } }
        if !desk.preferences.folders.isEmpty {
            Section(L("Gespeicherte Zielordner")) {
                ForEach(desk.preferences.folders) { folder in
                    DestinationSettings(desk: desk, folder: folder)
                }
            }
        }
        OriginalArchiveSection(desk: desk)
        Section {
            Button(L("Ablageregeln einrichten"), systemImage: "wand.and.stars") { desk.settings(.automation) }
        } footer: {
            Text(L("Beschreibungen helfen bei Vorschlägen. Unter „Regeln“ kannst du die automatische Ablage einschalten."))
        }
    }

    private var discoveryRow: some View {
        HStack(spacing: 12) {
            FolderSettingsIcon(symbol: "magnifyingglass")
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Vorhandene Ablageordner finden")).fontWeight(.semibold)
                Text(L("Suche in Dokumenten, Dropbox und lokalen Cloud-Ordnern."))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(L("Ordner suchen …")) { discovering = true }
                .buttonStyle(.borderedProminent)
                .fixedSize()
        }
        .padding(.vertical, 4)
        .sheet(isPresented: $discovering) { FolderDiscoverySheet(desk: desk) }
    }
}

struct FolderSettingsIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Color.scan)
            .frame(width: 36, height: 36)
            .background(Color.scan.opacity(0.10), in: .rect(cornerRadius: 8))
            .accessibilityHidden(true)
    }
}
