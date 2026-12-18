import ScanCore
import SwiftUI

struct InboxControls: View {
    let desk: Desk
    @State private var creating = false
    @State private var expanded = false
    private var inbox: URL { desk.preferences.inbox }
    private var latest: Receipt? {
        let matches: (Receipt) -> Bool = { item in
            item.fromInbox == true
                && item.source.deletingLastPathComponent().standardizedFileURL.path == inbox.standardizedFileURL.path
        }
        return [desk.items.first(where: matches), desk.repeats.first(where: matches)]
            .compactMap { $0 }.max { $0.received < $1.received }
    }

    var body: some View {
        Section(L("PDF-Eingang")) {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    desk.reveal(inbox)
                } label: {
                    Label(inbox.path(percentEncoded: false), systemImage: "tray.and.arrow.down")
                        .lineLimit(2).truncationMode(.middle)
                }.help(L("Eingang im Finder öffnen")).buttonStyle(.link)
                Button(L("Ordnerpfad kopieren"), systemImage: "doc.on.doc") {
                    desk.copyDestination(inbox.path(percentEncoded: false))
                }
                Button(L("Eingang ändern"), systemImage: expanded ? "chevron.down" : "chevron.right") {
                    expanded.toggle()
                }.buttonStyle(.link)
                    .disabled(desk.preferences.testInbox != nil)
                if expanded && desk.preferences.testInbox == nil {
                    InboxShortcut(desk: desk, creating: $creating).padding(.vertical, 8)
                }
            }
            Toggle(L("Eingang überwachen"), isOn: Binding(get: { !desk.paused }, set: { desk.paused = !$0 }))
            status
            ReceiptCheck(desk: desk).id(inbox)
        }.sheet(isPresented: $creating) {
            DestinationCreator(desk: desk, inbox: true) { _ in }
        }
    }

    @ViewBuilder private var status: some View {
        if desk.paused {
            Text(L("Bis zum Fortsetzen oder nächsten App-Start pausiert.")).foregroundStyle(.secondary)
        } else if let error = desk.watchError {
            Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
        } else if let latest, latest.stage == .failed {
            Label(
                L("Die letzte PDF konnte nicht verarbeitet werden. Öffne die Prüfung."), systemImage: "exclamationmark.triangle"
            )
            .foregroundStyle(.orange)
        } else if let latest {
            Label {
                let received = latest.received.formatted(
                    Date.FormatStyle(date: .abbreviated, time: .shortened, locale: AppLanguage.locale)
                )
                Text(L("Letzte PDF im Eingang · %@", received))
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.scan)
            }
        } else {
            Text(L("Noch keine PDF empfangen. Speichere einen Scan als PDF in diesem Ordner.")).foregroundStyle(.secondary)
        }
    }
}
