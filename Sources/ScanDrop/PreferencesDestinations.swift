import SwiftUI
import ScanCore

struct DestinationSettings: View {
    let desk: Desk
    let folder: Folder
    @State private var detail: String
    @State private var expanded = false
    @State private var askingRemoval = false
    @State private var askingForget = false

    init(desk: Desk, folder: Folder) {
        self.desk = desk
        self.folder = folder
        _detail = State(initialValue: folder.detail)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                FolderSettingsIcon(symbol: "folder.fill")
                VStack(alignment: .leading, spacing: 4) {
                    Text(folder.location.lastPathComponent).fontWeight(.semibold)
                    Text(
                        hasDuplicateName || folder.detail.isEmpty
                            ? folder.location.deletingLastPathComponent().path : folder.detail
                    )
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
                Menu {
                    Button(L("Im Finder zeigen"), systemImage: "arrow.up.right") { revealFolder(folder.location, desk: desk) }
                    Button(L("Beispiele vergessen …"), role: .destructive) { askingForget = true }
                        .disabled(folder.examples.isEmpty)
                    Button(L("Ablageziel entfernen …"), role: .destructive) { askingRemoval = true }
                } label: {
                    Label(L("Weitere Aktionen"), systemImage: "ellipsis.circle")
                        .labelStyle(.iconOnly)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            Button {
                expanded.toggle()
            } label: {
                Label(L("Beschreibung & Lernhinweise"), systemImage: expanded ? "chevron.down" : "chevron.right")
                    .contentShape(Rectangle())
            }
            .font(.caption)
            .buttonStyle(.borderless)
            .padding(.leading, 48)
            if expanded { details.padding(.vertical, 4).padding(.leading, 48) }
        }
        .confirmationDialog(L("Ablageziel entfernen?"), isPresented: $askingRemoval, titleVisibility: .visible) {
            Button(L("Ablageziel entfernen"), role: .destructive) {
                desk.change { $0.folders.removeAll { $0.id == folder.id } }
            }
        } message: {
            Text(
                L(
                    "„%@“ wird aus der Zielliste entfernt. Ordner und Dateien bleiben im Finder erhalten.",
                    folder.location.lastPathComponent)
            )
        }
        .confirmationDialog(L("Gespeicherte Beispiele vergessen?"), isPresented: $askingForget, titleVisibility: .visible) {
            Button(L("Beispiele vergessen"), role: .destructive) {
                update {
                    $0.examples.removeAll(); $0.learnedExamples = nil
                }
            }
        }
    }

    private var hasDuplicateName: Bool {
        desk.preferences.folders.contains {
            $0.id != folder.id && $0.location.lastPathComponent == folder.location.lastPathComponent
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(folder.location.path(percentEncoded: false))
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            TextField(L("Beschreibung"), text: $detail, prompt: Text(L("Welche Dokumente gehören hierher?")))
                .onSubmit { save() }
            if trimmedDetail.count > 500 {
                Text(L("Bitte die Beschreibung auf 500 Zeichen kürzen."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button(L("Beschreibung speichern"), action: save)
                    .disabled(trimmedDetail == folder.detail || trimmedDetail.count > 500)
                Text(L("%lld gespeicherte Beispiele", folder.examples.count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var trimmedDetail: String { detail.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        guard trimmedDetail.count <= 500 else { return }
        update { $0.detail = trimmedDetail }
    }

    private func update(_ edit: (inout Folder) -> Void) {
        desk.change { preferences in
            guard let index = preferences.folders.firstIndex(where: { $0.id == folder.id }) else { return }
            edit(&preferences.folders[index])
        }
    }
}
