import AppKit
import ScanCore
import Darwin
import SwiftUI

struct BatchImport: View {
    let desk: Desk
    @Environment(\.dismiss) private var dismiss
    @State private var folder: URL?
    @State private var recursive = false
    @State private var preview: BatchPreview?
    @State private var work: Task<Void, Never>?
    @State private var importing = false
    @State private var completed = 0
    @State private var skipped = 0
    @State private var total = 0
    @State private var status: String?
    @State private var issue: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("Ordner importieren")).font(.system(size: 24, weight: .semibold))
            Text(
                L(
                    "ScanDrop kopiert ausgewählte PDFs in die eigene Bibliothek. Die Dateien im Finder behalten ihre Namen und Inhalte."
                )
            )
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            choices
                .disabled(work != nil)
            Divider()
            results
            HStack(spacing: 8) {
                Button(work == nil ? L("Schließen") : L("Abbrechen")) {
                    if let work { work.cancel() } else { dismiss() }
                }
                .keyboardShortcut(.cancelAction)
                Spacer()
                if let preview, !preview.files.isEmpty {
                    Button(preview.files.count == 1 ? L("1 PDF importieren") : L("%lld PDFs importieren", preview.files.count)) {
                        admit(preview)
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(work != nil)
                } else {
                    Button(L("Vorschau erstellen"), action: prepare)
                        .keyboardShortcut(.defaultAction)
                        .disabled(folder == nil || work != nil)
                }
            }
        }
        .padding(24)
        .frame(width: 520)
        .interactiveDismissDisabled(work != nil)
        .onDisappear { work?.cancel() }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(L("Ordner wählen …"), action: chooseFolder)
                if let folder {
                    Text(folder.path(percentEncoded: false))
                        .truncationMode(.middle).lineLimit(1).foregroundStyle(.secondary)
                }
            }
            Toggle(L("Unterordner einbeziehen"), isOn: $recursive)
                .onChange(of: recursive) { resetPreview() }
        }
    }

    @ViewBuilder private var results: some View {
        if let preview {
            let size = preview.bytes.formatted(.byteCount(style: .file).locale(AppLanguage.locale))
            Text(
                preview.files.count == 1 ? L("1 PDF · %@", size) : L("%lld PDFs · %@", preview.files.count, size)
            )
            .monospacedDigit()
            .font(.system(size: 17, weight: .semibold))
            Text(
                preview.errors == 1
                    ? L("%lld übersprungen · 1 Lesefehler", preview.skipped)
                    : L("%lld übersprungen · %lld Lesefehler", preview.skipped, preview.errors)
            )
            .foregroundStyle(.secondary)
            if preview.limitReached {
                Label(
                    L("Das Limit für diese Vorschau ist erreicht. Wähle für weitere Dateien einen kleineren Ordner."),
                    systemImage: "exclamationmark.triangle"
                )
                .foregroundStyle(.orange)
            }
        } else if work == nil, status == nil {
            Text(
                L(
                    "Bis zu %lld PDFs pro Durchlauf. Die Vorschau zählt bereits erfasste Dateien und nicht verfügbare Einträge als übersprungen.",
                    BatchPreview.maximumFiles)
            )
            .foregroundStyle(.secondary)
        }
        if importing {
            ProgressView(value: Double(completed + skipped), total: Double(total)) {
                Text(L("%lld von %lld geprüft · %lld eingereiht", completed + skipped, total, completed))
            }
        } else if work != nil {
            ProgressView(L("Ordner wird geprüft …")).controlSize(.small)
        }
        if let status { Text(status).foregroundStyle(.secondary) }
        if let issue {
            Label(issue, systemImage: "exclamationmark.circle").foregroundStyle(.red)
        }
    }

    private func chooseFolder() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = false
        picker.resolvesAliases = false
        picker.prompt = L("Für Stapel auswählen")
        guard picker.runModal() == .OK, let url = picker.url else { return }
        folder = url.standardizedFileURL
        resetPreview()
    }

    private func resetPreview() {
        preview = nil
        status = nil
        issue = nil
    }

    private func prepare() {
        guard let folder else { return }
        resetPreview()
        let recursive = self.recursive
        let excluded = [desk.store.root, desk.preferences.inbox]
        let known = desk.knownStamps
        let library = desk.store.root
        work = Task {
            defer { work = nil }
            do {
                let scan = Task.detached(priority: .utility) {
                    let result = try BatchPreview.scan(folder, recursive: recursive, excluded: excluded, known: known)
                    if !result.files.isEmpty { try BatchPreview.checkCapacity(library, bytes: result.bytes) }
                    return result
                }
                let result = try await withTaskCancellationHandler {
                    try await scan.value
                } onCancel: {
                    scan.cancel()
                }
                try Task.checkCancellation()
                preview = result
            } catch is CancellationError {
                status = L("Vorschau abgebrochen.")
            } catch {
                issue = error.localizedDescription
            }
        }
    }

    private func admit(_ batch: BatchPreview) {
        let library = desk.store.root
        importing = true
        completed = 0
        skipped = 0
        total = batch.files.count
        status = nil
        issue = nil
        work = Task {
            defer {
                importing = false
                work = nil
            }
            do {
                try await Task.detached(priority: .utility) {
                    try BatchPreview.checkCapacity(library, bytes: batch.bytes)
                }.value
                preview = nil
                for file in batch.files {
                    try Task.checkCancellation()
                    let excluded = [desk.store.root, desk.preferences.inbox]
                    let current = await Task.detached(priority: .utility) {
                        try? BatchPreview.revalidate(file, root: batch.root, excluded: excluded)
                    }.value
                    try Task.checkCancellation()
                    guard let current, !desk.items.contains(where: { $0.stamp == current.stamp }) else {
                        skipped += 1
                        continue
                    }
                    try desk.enqueue(current)
                    completed += 1
                }
                status =
                    completed == 1
                    ? L("1 PDF eingereiht · %lld übersprungen.", skipped)
                    : L("%lld PDFs eingereiht · %lld übersprungen.", completed, skipped)
            } catch is CancellationError {
                status =
                    completed == 1
                    ? L("Abgebrochen. Die bereits eingereihte PDF bleibt im Eingang.")
                    : L("Abgebrochen. %lld bereits eingereihte PDFs bleiben im Eingang.", completed)
            } catch {
                issue =
                    completed == 1
                    ? L("1 PDF eingereiht. %@", error.localizedDescription)
                    : L("%lld PDFs eingereiht. %@", completed, error.localizedDescription)
            }
        }
    }
}
