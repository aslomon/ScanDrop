import ScanCore
import SwiftUI

@MainActor @Observable
final class InboxProbe {
    var receiptID: String?
    var issue: String?
    var ready = false

    func start(_ desk: Desk) async {
        let inbox = desk.preferences.inbox
        do {
            if desk.preferences.testInbox?.path != inbox.path {
                let stamps = try await Task.detached(priority: .utility) { try Self.snapshot(inbox) }.value
                guard !Task.isCancelled, desk.preferences.inbox == inbox, !desk.paused else { return }
                guard stamps.isSubset(of: desk.knownStamps) else {
                    throw Problem(L("Im Eingang wartet noch eine PDF. Warte kurz und starte den Test erneut."))
                }
                desk.change { $0.testInbox = inbox }
                guard desk.preferences.testInbox == inbox else { throw Problem(L("Test konnte nicht gespeichert werden.")) }
            }
            ready = true
            try await Task.sleep(for: .seconds(120))
            if receiptID == nil { issue = L("Noch keine PDF empfangen. Prüfe Zielordner und Profil am Gerät.") }
        } catch is CancellationError {
            return
        } catch { issue = error.localizedDescription }
    }

    private nonisolated static func snapshot(_ inbox: URL) throws -> Set<String> {
        guard inbox.isFileURL, inbox.resolvingSymlinksInPath().path == inbox.path,
            FileManager.default.isReadableFile(atPath: inbox.path)
        else { throw Problem(L("Eingang nicht erreichbar. Prüfe den gewählten Ordner.")) }
        let files = try FileManager.default.contentsOfDirectory(
            at: inbox, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        guard files.count <= 20_000 else { throw Problem(L("Zu viele Dateien für den Eingangstest.")) }
        return try Set(files.filter { $0.pathExtension.lowercased() == "pdf" }.map { try Intake($0).stamp })
    }
}

struct ReceiptCheck: View {
    let desk: Desk
    @State private var checking = false

    var body: some View {
        let waiting = desk.preferences.testInbox?.path == desk.preferences.inbox.path
        if waiting {
            HStack {
                Label(L("Test aktiv · Nächste PDF zur Prüfung"), systemImage: "clock")
                Spacer()
                Button(L("Abbrechen")) { desk.change { $0.testInbox = nil } }
            }
        }
        Button(waiting ? L("Testscan anzeigen …") : L("Testscan prüfen …"), systemImage: "doc.viewfinder") { checking = true }
            .disabled(desk.paused)
            .sheet(isPresented: $checking) { ReceiptCheckSheet(desk: desk) }
    }
}

private struct ReceiptCheckSheet: View {
    let desk: Desk
    @State private var probe = InboxProbe()
    @Environment(\.dismiss) private var dismiss
    private var arrival: Receipt? {
        guard let id = probe.receiptID else { return nil }
        return desk.items.first { $0.id == id } ?? desk.repeats.first { $0.id == id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(L("Testscan prüfen"), systemImage: "doc.viewfinder")
                .font(.title2.weight(.semibold))
            if let item = arrival {
                receipt(item)
            } else if let problem = probe.issue {
                Label(problem, systemImage: "exclamationmark.triangle")
            } else if !probe.ready {
                ProgressView(L("Eingang wird geprüft …")).controlSize(.small)
            } else {
                Text(L("Scanne jetzt ein Testblatt als neue PDF in diesen Ordner."))
                Text(desk.preferences.inbox.path(percentEncoded: false)).textSelection(.enabled).foregroundStyle(.secondary)
                Text(L("ScanDrop prüft zwei Minuten lang, ob eine PDF ankommt."))
                if let error = desk.watchError { Text(error).foregroundStyle(.orange) }
            }
            if arrival == nil && probe.ready {
                Text(
                    L(
                        "Für die nächste PDF pausiert die automatische Ablage, auch nach dem Schließen oder einem Neustart. Danach gelten deine Regeln wieder."
                    )
                )
                .foregroundStyle(.secondary)
            }
            HStack {
                if arrival == nil && probe.ready {
                    Button(L("Test abbrechen")) {
                        desk.change { $0.testInbox = nil }
                        dismiss()
                    }
                }
                Spacer()
                Button(L("Schließen")) { dismiss() }.keyboardShortcut(.cancelAction)
                if let item = arrival, let target = desk.knownReceipt(stamp: item.stamp), target.pages > 0 {
                    Button(L("Dokument ansehen")) {
                        dismiss(); desk.openReceipt(target)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(24).frame(width: 440).fixedSize(horizontal: false, vertical: true)
        .task {
            desk.inboxProbe = probe
            await probe.start(desk)
        }
        .onDisappear { if desk.inboxProbe === probe { desk.inboxProbe = nil } }
    }

    @ViewBuilder private func receipt(_ item: Receipt) -> some View {
        if item.stage == .failed {
            Label(item.issue ?? L("PDF konnte nicht gelesen werden."), systemImage: "exclamationmark.triangle")
        } else if item.repeatOf != nil {
            Label(L("PDF erneut empfangen. Die Datei ist bereits in ScanDrop."), systemImage: "doc.on.doc")
        } else if item.pages > 0 {
            Label(
                item.pages == 1 ? L("PDF empfangen · 1 Seite") : L("PDF empfangen · %lld Seiten", item.pages),
                systemImage: "checkmark.circle.fill"
            ).foregroundStyle(Color.scan)
            Text(
                item.firstTextPage == nil
                    ? L("Kein Text erkannt. Prüfe das Blatt.") : L("Text erkannt. Die PDF liegt zur Prüfung bereit."))
            if let issue = item.issue { Text(issue).foregroundStyle(.orange) }
        } else {
            ProgressView(L("PDF empfangen. Verarbeitung läuft …")).controlSize(.small)
        }
        Text(L("Geprüft wird der PDF-Eingang. Der Absender lässt sich daraus nicht bestimmen.")).font(.caption).foregroundStyle(
            .secondary)
    }
}
