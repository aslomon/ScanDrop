import SwiftUI
import ScanCore

struct FilingRules: View {
    let desk: Desk
    @State private var draft: FilingRule
    @State private var expanded = false
    @State private var creating = false
    @State private var preview: FilingRulePreview?
    @State private var checking = false

    init(desk: Desk) {
        self.desk = desk
        _draft = State(initialValue: FilingRule(folderID: desk.preferences.folders.first?.id ?? "", issuer: "", documentType: ""))
    }

    var body: some View {
        Section {
            if folders.isEmpty {
                Text(L("Wähle zuerst einen Ordner, in dem ScanDrop passende PDFs ablegen soll."))
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button(L("Neuer Ordner …"), systemImage: "folder.badge.plus") { creating = true }
                    Button(L("Bestehenden wählen …")) {
                        if let folderID = desk.addFolder() { draft.folderID = folderID }
                    }
                }
            } else if rules.isEmpty || expanded {
                editor
                if !rules.isEmpty {
                    Button(L("Entwurf verwerfen")) { resetEditor() }
                }
            } else {
                Button(L("Ablageregel erstellen"), systemImage: "plus") { expanded = true }
            }
        } header: {
            Text(L("Automatische Ablage"))
        } footer: {
            Text(
                L(
                    "Regeln gelten für neue PDFs im überwachten Eingang. Ist die Ablage mehrdeutig, landet der Scan in der Prüfung."
                ))
        }
        .sheet(isPresented: $creating) {
            DestinationCreator(desk: desk) { folder in draft.folderID = folder.id }
        }
        .onChange(of: folders.map(\.id)) { selectDefaultFolder() }
        .onChange(of: draft) { preview = nil }
        if !rules.isEmpty {
            Section(L("Gespeicherte Regeln")) {
                ForEach(rules) { rule in
                    ruleRow(rule)
                }
            }
        }
    }

    private var folders: [Folder] { desk.preferences.folders }
    private var rules: [FilingRule] { desk.preferences.automaticRules ?? [] }
    private var destination: Folder? { folders.first { $0.id == draft.folderID } }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("Ablageregel erstellen")).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Menu(L("Beispiel einsetzen")) {
                    Button(L("Rechnung")) { useExample(issuer: L("Muster GmbH"), documentType: L("Rechnung")) }
                    Button(L("Jahresabrechnung")) {
                        useExample(issuer: L("Stadtwerke Nord"), documentType: L("Jahresabrechnung"))
                    }
                }
                .fixedSize()
            }
            Text(L("Trage zwei genaue Textstellen ein. Beide müssen auf der ersten Seite stehen."))
                .foregroundStyle(.secondary)
            LabeledContent(L("Absender")) {
                TextField(L("Absender"), text: $draft.issuer, prompt: Text(L("z. B. Muster GmbH"))).labelsHidden()
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 320)
            }
            LabeledContent(L("Dokumentart")) {
                TextField(L("Dokumentart"), text: $draft.documentType, prompt: Text(L("z. B. Rechnung"))).labelsHidden()
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 320)
            }
            Picker(L("Ablageziel"), selection: $draft.folderID) {
                ForEach(folders) { folder in
                    Text(folderTitle(folder)).tag(folder.id)
                }
            }
            draftStatus
            HStack(spacing: 8) {
                Button(L("Vorschau prüfen")) { checkDraft() }
                    .disabled(validationMessage != nil)
                Button(L("Regel aktivieren")) { save() }
                    .buttonStyle(.borderedProminent)
                    .disabled(validationMessage != nil || preview?.rule != draft || preview?.hasConflict != false)
            }
            if checking { ProgressView(L("Erste Seiten prüfen …")).controlSize(.small) }
            if let preview { previewSummary(preview) }
        }
        .disabled(checking)
        .padding(.vertical, 4)
    }

    @ViewBuilder private var draftStatus: some View {
        if let message = validationMessage {
            Text(message).foregroundStyle(.secondary)
        } else if let destination {
            Text(
                L(
                    "Stehen „%@“ und „%@“ auf Seite 1, legt ScanDrop die PDF automatisch in „%@“ ab.", draft.issuer,
                    draft.documentType, folderTitle(destination))
            )
            .help(destination.location.path(percentEncoded: false))
        }
    }

    private var validationMessage: String? {
        if let message = draft.validationMessage { return message }
        guard destination != nil else { return L("Wähle einen Zielordner.") }
        let matching = rules.filter { draft.hasSamePhrases(as: $0) }
        if matching.contains(where: { $0.folderID == draft.folderID }) {
            return L("Für diese beiden Textstellen und diesen Ordner gibt es bereits eine Regel.")
        }
        if matching.contains(where: { rule in folders.contains { $0.id == rule.folderID } }) {
            return L("Diese beiden Textstellen sind bereits einem anderen Zielordner zugeordnet.")
        }
        return nil
    }

    private func folderTitle(_ folder: Folder) -> String {
        let name = folder.location.lastPathComponent
        return folders.filter { $0.location.lastPathComponent == name }.count == 1
            ? name : folder.location.path(percentEncoded: false)
    }

    private func ruleRow(_ rule: FilingRule) -> some View {
        let folder = folders.first { $0.id == rule.folderID }
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("„%@“ und „%@“ auf Seite 1", rule.issuer, rule.documentType))
                Text(folder.map { L("Automatisch nach „%@“", folderTitle($0)) } ?? L("Inaktiv · Ablageziel entfernt"))
                    .foregroundStyle(.secondary)
                    .help(folder?.location.path(percentEncoded: false) ?? L("Ablageziel entfernt"))
            }
            Spacer()
            Button(L("Entfernen"), role: .destructive) {
                desk.change { $0.automaticRules?.removeAll { $0.id == rule.id } }
            }
            .accessibilityLabel(L("Ablageregel für %@ und %@ entfernen", rule.issuer, rule.documentType))
        }
    }

    private func previewSummary(_ preview: FilingRulePreview) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Treffer in vorhandenen Belegen: %lld", preview.count)).fontWeight(.medium)
            ForEach(preview.examples) { item in
                Text(item.name).foregroundStyle(.secondary).lineLimit(1).help(item.name)
            }
            if preview.hasConflict {
                Label(
                    L("Mindestens ein Treffer liegt in einem anderen Ordner. Präzisiere die Textstellen."),
                    systemImage: "exclamationmark.triangle"
                )
                .foregroundStyle(.red)
            } else if preview.count == 0 {
                Text(
                    L("Kein vorhandener Beleg enthält beide Textstellen auf Seite 1. Prüfe die Schreibweise vor dem Aktivieren.")
                )
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func useExample(issuer: String, documentType: String) {
        draft.issuer = issuer
        draft.documentType = documentType
        preview = nil
    }

    private func selectDefaultFolder() {
        guard destination == nil else { return }
        draft.folderID = folders.first?.id ?? ""
    }

    private func resetEditor() {
        draft = FilingRule(folderID: folders.first?.id ?? "", issuer: "", documentType: "")
        preview = nil
        expanded = false
    }

    private func checkDraft() {
        guard validationMessage == nil else { return }
        let rule = draft
        let library = desk.store
        let receipts = desk.items
        preview = nil
        checking = true
        Task {
            defer { checking = false }
            do {
                let report = try await Task.detached(priority: .utility) {
                    try FilingRulePreview.evaluate(rule, receipts: receipts, store: library)
                }.value
                guard draft == rule else { return }
                preview = report
            } catch { desk.error = L("Vorschau nicht möglich. %@", error.localizedDescription) }
        }
    }

    private func save() {
        guard validationMessage == nil, let checked = preview, checked.rule == draft, !checked.hasConflict else { return }
        guard checked.documents == FilingRulePreview.snapshot(desk.items) else {
            desk.error = L("Die Bibliothek hat sich geändert. Prüfe die neue Vorschau vor dem Aktivieren.")
            checkDraft()
            return
        }
        var rule = draft
        rule.issuer = draft.issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        rule.documentType = draft.documentType.trimmingCharacters(in: .whitespacesAndNewlines)
        desk.change { $0.automaticRules = ($0.automaticRules ?? []) + [rule] }
        guard rules.contains(where: { $0.id == rule.id }) else { return }
        resetEditor()
    }
}
