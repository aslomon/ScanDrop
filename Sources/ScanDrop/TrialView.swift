import AppKit
import ScanCore
import Observation
import OSLog
import SwiftUI

struct TrialView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var trial = FilingTrial()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            preview
            HStack(spacing: 12) {
                status
                Spacer()
                Button(L("Schließen")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 560, height: 560)
        .task { await trial.run() }
        .onDisappear { trial.close() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(L("ScanDrop ausprobieren"), systemImage: "doc.viewfinder")
                .font(.system(size: 24, weight: .semibold))
            Text(L("ScanDrop empfängt dieselbe Musterrechnung zweimal unter verschiedenen Namen."))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Text(L("Nur lokal, ohne Scanner. Beim Schließen entfernt ScanDrop die Testdateien."))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
    }

    private var preview: some View {
        Group {
            if let url = trial.preview {
                PageView(url: url, page: 1)
                    .padding(8)
                    .accessibilityLabel(L("Vorschau der abgelegten Musterrechnung"))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private var status: some View {
        if let message = trial.failure {
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.system(size: 13))
                .foregroundStyle(.red)
        } else if trial.finished {
            VStack(alignment: .leading, spacing: 4) {
                Label(L("Eine PDF-Datei in der Testablage"), systemImage: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.scan)
                Text(L("Die zweite Übertragung wurde als Wiederholung erkannt."))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        } else {
            ProgressView(trial.progress)
                .controlSize(.small)
                .font(.system(size: 13))
        }
    }
}

@Observable @MainActor
private final class FilingTrial {
    private static let issuer = "Musterwerk"
    private static let documentType = "Musterrechnung"

    private(set) var progress = L("Beispiel vorbereiten …")
    private(set) var preview: URL?
    private(set) var finished = false
    private(set) var failure: String?
    private var started = false
    private var running = false
    private var closed = false
    private var directory: TrialDirectory?
    private var desk: Desk?

    func run() async {
        guard !started, !closed else { return }
        started = true
        running = true
        defer {
            running = false
            if closed || Task.isCancelled { close() }
        }
        do {
            try await exercise()
            finished = true
        } catch is CancellationError {
            return
        } catch {
            failure = error.localizedDescription
        }
    }

    func close() {
        closed = true
        guard !running, let directory else { return }
        self.directory = nil
        let activeDesk = desk
        desk = nil
        Task {
            // A reconcile may have handed off work to Desk's own task.
            while activeDesk?.busy == true { try await Task.sleep(for: .milliseconds(150)) }
            directory.remove()
        }
    }

    private func exercise() async throws {
        let directory = try TrialDirectory()
        self.directory = directory
        let desk = try makeDesk(at: directory.root)
        self.desk = desk
        let inbox = desk.preferences.inbox
        let data = TrialPage().dataWithPDF(inside: TrialPage.pageBounds)
        try data.write(to: inbox.appending(path: "Musterrechnung.pdf"), options: .atomic)
        progress = L("Beispiel aus dem Eingang ablegen …")
        try await reconcile(desk)
        guard desk.items.count == 1, let original = desk.items.first,
            original.stage == .filed, original.usedRule == true, let output = original.exported,
            output.deletingLastPathComponent().path == desk.preferences.folders.first?.location.path
        else {
            throw Problem(desk.items.first?.issue ?? L("Die Musterrechnung wurde nicht automatisch abgelegt."))
        }
        preview = output
        progress = L("Wiederholte Übertragung prüfen …")
        try data.write(to: inbox.appending(path: "Musterrechnung erneut.pdf"), options: .atomic)
        try await reconcile(desk)
        try verify(desk, original: original, output: output)
    }

    private func makeDesk(at root: URL) throws -> Desk {
        let library = try Library(directory: root)
        let desk = try Desk(library: library, notificationsEnabled: false)
        let inbox = root.appending(path: "Inbox", directoryHint: .isDirectory)
        let destination = root.appending(path: "Testablage", directoryHint: .isDirectory)
        try Library.create(destination)
        let folder = Folder(location: destination)
        let rule = FilingRule(folderID: folder.id, issuer: Self.issuer, documentType: Self.documentType)
        desk.preferences = Preferences(inbox: inbox, folders: [folder], automaticRules: [rule])
        return desk
    }

    private func reconcile(_ desk: Desk) async throws {
        try checkOpen()
        await desk.reconcile()
        try checkWatch(desk)
        try await Task.sleep(for: .seconds(1))
        try checkOpen()
        await desk.reconcile()
        try checkWatch(desk)

        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(20))
        while desk.busy, clock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        try checkOpen()
        guard !desk.busy else { throw Problem(L("Die Verarbeitung hat 20 Sekunden überschritten.")) }
        if let message = desk.error { throw Problem(message) }
    }

    private func checkWatch(_ desk: Desk) throws {
        try checkOpen()
        if let message = desk.watchError { throw Problem(message) }
    }

    private func checkOpen() throws {
        if closed { throw CancellationError() }
        try Task.checkCancellation()
    }

    private func verify(_ desk: Desk, original: Receipt, output: URL) throws {
        guard desk.items.count == 1, desk.items.first?.id == original.id,
            desk.repeats.count == 1, desk.repeats.first?.repeatOf == original.id
        else { throw Problem(L("Die zweite Übertragung wurde der ersten Datei nicht zugeordnet.")) }

        let files = try FileManager.default.contentsOfDirectory(
            at: output.deletingLastPathComponent(), includingPropertiesForKeys: [.isRegularFileKey])
        guard files.count == 1, let file = files.first,
            file.lastPathComponent == output.lastPathComponent,
            try Library.identity(file) == original.outputIdentity,
            try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
            let outputHash = original.outputHash, try Library.digest(output) == outputHash
        else { throw Problem(L("In der Testablage wurde keine einzelne gültige PDF-Datei gefunden.")) }
    }
}

private struct TrialDirectory {
    let root: URL
    private let parent: URL
    private let identity: stat

    init() throws {
        // The system temporary URL can start with /var, a symlink rejected by anchored publication.
        let cache = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        parent = cache.resolvingSymlinksInPath().standardizedFileURL
        root = parent.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        guard mkdir(root.path, 0o700) == 0 else {
            throw Problem(L("Der lokale Testordner konnte nicht erstellt werden."))
        }
        var info = stat()
        guard lstat(root.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else {
            throw Problem(L("Der lokale Testordner konnte nicht identifiziert werden."))
        }
        identity = info
    }

    func remove() {
        var current = stat()
        guard UUID(uuidString: root.lastPathComponent) != nil,
            root.deletingLastPathComponent().path == parent.path,
            root.resolvingSymlinksInPath().path == root.path,
            lstat(root.path, &current) == 0, current.st_mode & S_IFMT == S_IFDIR,
            current.st_ino == identity.st_ino, current.st_dev == identity.st_dev
        else { return }
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Logger(subsystem: "ScanDrop", category: "Trial")
                .error("Couldn't remove trial directory: \(error.localizedDescription, privacy: .private)")
        }
    }
}

@MainActor
private final class TrialPage: NSView {
    static let pageBounds = NSRect(x: 0, y: 0, width: 420, height: 520)

    init() { super.init(frame: Self.pageBounds) }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        bounds.fill()
        text("MUSTERWERK", at: NSPoint(x: 32, y: 32), size: 12, weight: .semibold)
        text("Musterrechnung", at: NSPoint(x: 32, y: 88), size: 32, weight: .semibold)
        text("Beleg MW-001", at: NSPoint(x: 32, y: 147), size: 14)
        text("Position", at: NSPoint(x: 32, y: 224), size: 12, weight: .semibold)
        text("Betrag", at: NSPoint(x: 310, y: 224), size: 12, weight: .semibold)
        NSColor(srgbRed: 0.03, green: 0.48, blue: 0.45, alpha: 1).setFill()
        NSRect(x: 32, y: 248, width: 356, height: 1).fill()
        text("Notizbuch aus Recyclingpapier", at: NSPoint(x: 32, y: 265), size: 14)
        text("12,00 €", at: NSPoint(x: 310, y: 265), size: 14)
        text("Fiktiver Beleg für den ScanDrop-Test", at: NSPoint(x: 32, y: 473), size: 12)
    }

    private func text(_ value: String, at point: NSPoint, size: CGFloat, weight: NSFont.Weight = .regular) {
        NSAttributedString(
            string: value,
            attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: NSColor.black]
        ).draw(at: point)
    }
}
