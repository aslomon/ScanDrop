import Accessibility
import ScanCore
import AppKit
import SwiftUI

struct DestinationCreator: View {
    let desk: Desk
    let inbox: Bool
    let onCreated: (Folder) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool
    @State private var parent: URL
    @State private var name = ""
    @State private var detail = ""
    @State private var issue: String?
    @State private var created: CreatedDestination?

    init(desk: Desk, parent: URL = .documentsDirectory, inbox: Bool = false, onCreated: @escaping (Folder) -> Void) {
        self.desk = desk
        self.inbox = inbox
        _name = State(initialValue: inbox ? L("ScanDrop Eingang") : "")
        self.onCreated = onCreated
        _parent = State(initialValue: parent.resolvingSymlinksInPath().standardizedFileURL)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(inbox ? L("Neuen Eingang erstellen") : L("Neuen Zielordner erstellen"), systemImage: "folder.badge.plus")
                .font(.system(size: 24, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            fields.disabled(created != nil)
            if let issue {
                Label(issue, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack(spacing: 8) {
                Button(created == nil ? L("Abbrechen") : L("Schließen")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(created == nil ? L("Ordner erstellen") : L("Erneut speichern"), action: create)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 496)
        .onAppear { nameFocused = true }
        .onChange(of: name) { issue = nil }
        .onChange(of: detail) { issue = nil }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Ordnername")).fontWeight(.medium)
                TextField(L("Ordnername"), text: $name, prompt: Text(inbox ? L("ScanDrop Eingang") : L("z. B. Versicherungen")))
                    .labelsHidden()
                    .focused($nameFocused)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(L("Speicherort")).fontWeight(.medium)
                    Spacer()
                    Button(L("Ändern …"), action: chooseParent)
                        .accessibilityLabel(L("Speicherort ändern"))
                }
                Text(parent.path(percentEncoded: false))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(parent.path(percentEncoded: false))
            }
            if inbox {
                Text(
                    L(
                        "ScanDrop überwacht danach den neuen Ordner. Der bisherige Eingang bleibt erhalten. Der neue Ordner wird nicht im Netzwerk freigegeben."
                    )
                )
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                descriptionFields
            }
        }
    }

    private var descriptionFields: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Beschreibung für Ablagevorschläge · optional")).fontWeight(.medium)
            TextField(
                L("Beschreibung für Ablagevorschläge"), text: $detail,
                prompt: Text(L("z. B. Versicherungspolicen und Beitragsrechnungen")), axis: .vertical
            )
            .labelsHidden()
            .lineLimit(2...4)
        }
    }

    private func chooseParent() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = false
        picker.directoryURL = parent
        picker.message = L("Wähle den Ordner, in dem ScanDrop den neuen Ordner erstellen soll.")
        picker.prompt = L("Speicherort wählen")
        guard picker.runModal() == .OK, let url = picker.url else { return }
        parent = url.resolvingSymlinksInPath().standardizedFileURL
        issue = nil
    }

    private func create() {
        do {
            let destination =
                try created ?? CreatedDestination(parent: parent, name: name, detail: detail, desk: desk, inbox: inbox)
            created = destination
            try destination.save(to: desk)
            onCreated(destination.folder)
            dismiss()
        } catch {
            issue = error.localizedDescription
            AccessibilityNotification.Announcement(error.localizedDescription).post()
        }
    }
}
