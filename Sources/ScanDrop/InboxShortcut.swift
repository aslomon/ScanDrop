import ScanCore
import SwiftUI

extension ShareRecord {
    // Only suggest an owner-controlled inbox registered by the local administrator.
    static func directInbox(model: String?) throws -> URL? {
        let url = InboxBoundary.direct
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_uid == geteuid(),
            info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o077 == 0,
            url.resolvingSymlinksInPath().path == url.path,
            let record = try lookup(url), record.smbName == "ScanDrop",
            record.smbGuestAccess == 0, record.smbReadOnly == 0,
            record.smbSealed == 0 || model?.hasPrefix("ScanSnap iX1600") != true
        else { return nil }
        return url
    }
}

struct InboxShortcut: View {
    let desk: Desk
    @Binding var creating: Bool
    @Environment(\.scenePhase) private var phase
    @State private var direct: URL?
    @State private var problem: String?
    @State private var confirm = false
    private var local: Bool { desk.preferences.inbox.path == desk.localInbox.path }
    private var model: String? { desk.preferences.scanner?.model }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(L("Neuer Eingang …")) { creating = true }
                Button(L("Bestehenden wählen …")) { desk.pickInbox() }
            }
            if let direct, local {
                Button(L("WLAN-Eingang „ScanDrop“ verwenden")) { confirm = true }
                    .help(direct.path)
            } else if !local {
                Button(L("Zum privaten Mac-Eingang wechseln")) { confirm = true }
            }
            if let problem { Text(problem).foregroundStyle(.secondary) }
        }
        .task(id: model) { await refresh() }
        .onChange(of: phase) { if phase == .active { Task { await refresh() } } }
        .confirmationDialog(L("Eingang wechseln?"), isPresented: $confirm) {
            Button(L("Eingang wechseln")) {
                if local {
                    Task { await activateDirectInbox() }
                } else {
                    desk.useInbox(desk.localInbox)
                }
            }
            Button(L("Abbrechen"), role: .cancel) {}
        } message: {
            Text(
                L(
                    "ScanDrop überwacht nur den gewählten Ordner. Auch vorhandene PDFs werden geprüft. Aktive Regeln können sie sofort ablegen."
                )
            )
        }
    }

    private func refresh() async {
        let selected = model
        do {
            let url = try await Task.detached(priority: .utility) { try ShareRecord.directInbox(model: selected) }.value
            guard !Task.isCancelled, selected == model else { return }
            direct = url
            problem = nil
        } catch {
            if !Task.isCancelled {
                direct = nil
                problem = L("WLAN-Eingang konnte nicht geprüft werden.")
            }
        }
    }

    private func activateDirectInbox() async {
        await refresh()
        guard let direct, local else {
            desk.error = L("WLAN-Eingang nicht mehr verfügbar. Bitte Freigabe prüfen.")
            return
        }
        desk.useInbox(direct)
    }
}
