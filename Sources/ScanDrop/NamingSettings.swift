import ScanCore
import SwiftUI

struct NamingSettings: View {
    let desk: Desk
    @State private var editing = false

    var body: some View {
        Section(L("Dateinamen")) {
            LabeledContent {
                Button(L("Vorlage bearbeiten …")) { editing = true }
            } label: {
                Label(
                    desk.preferences.naming?.enabled == true
                        ? L("Dateinamenvorlage aktiv") : L("Dateinamenvorlage aus"),
                    systemImage: "doc.text")
            }
        }
        .sheet(isPresented: $editing) { NamingTemplateSheet(desk: desk) }
    }
}

private struct NamingTemplateSheet: View {
    let desk: Desk
    @Environment(\.dismiss) private var dismiss
    @State private var draft: NamingPreferences
    @State private var kind = NamingKind.general
    @State private var issue: String?
    private let original: NamingPreferences

    init(desk: Desk) {
        self.desk = desk
        let preferences = desk.preferences.naming ?? NamingPreferences()
        original = preferences
        _draft = State(initialValue: preferences)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("Vorlage für Dateinamen"))
                .font(.system(size: 24, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            form
            if let issue {
                Label(issue, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button(L("Abbrechen")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(L("Speichern"), action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft == original)
            }
        }
        .padding(24)
        .frame(width: 520, height: 560)
    }

    private var form: some View {
        Form {
            Section {
                Toggle(L("Vorlage für neue Ablagen verwenden"), isOn: $draft.enabled)
            } footer: {
                Text(
                    L("Die Vorlage benennt die durchsuchbare Kopie. Originaldateien bleiben erhalten.")
                )
            }
            Section {
                Picker(L("Schema bearbeiten"), selection: $kind) {
                    ForEach(NamingKind.allCases, id: \.self) { type in
                        Text(type == .general ? L("Standardschema") : type.title).tag(type)
                    }
                }
                if kind != .general { overrideControl }
                example
            }
            Section {
                ForEach(rowFields, id: \.self) { field in
                    fieldRow(field)
                }
                Picker(L("Trennzeichen für alle Dokumentarten"), selection: $draft.separator) {
                    Text(L("Gedankenstrich (–)")).tag(" – ")
                    Text(L("Bindestrich (-)")).tag(" - ")
                    Text(L("Unterstrich (_)")).tag("_")
                    Text(L("Leerzeichen")).tag(" ")
                }
            } header: {
                Text(L("Bestandteile in Reihenfolge"))
            } footer: {
                Text(
                    L("Fehlende Angaben entfallen. Beim Datum gilt das Dokumentdatum, ersatzweise das Empfangsdatum.")
                )
            }
        }
        .formStyle(.grouped)
    }

    private var overrideControl: some View {
        HStack {
            Text(inheritsStandard ? L("Verwendet das Standardschema") : L("Eigenes Schema"))
            Spacer()
            Button(
                inheritsStandard ? L("Anpassen") : L("Standardschema übernehmen"),
                action: toggleInheritance
            ).buttonStyle(.link)
        }
    }

    private var example: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(draft.enabled ? L("Beispiel für einen Dateinamen") : L("Beispiel bei aktivierter Vorlage"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(draft.preview(for: kind))
                .font(.callout.monospaced())
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var inheritsStandard: Bool { kind != .general && draft.overrides[kind.rawValue] == nil }

    private var orderedFields: [NamingField] {
        let fields = kind == .general ? draft.fields : draft.overrides[kind.rawValue] ?? draft.fields
        var seen = Set<NamingField>()
        return fields.filter { seen.insert($0).inserted }
    }

    private var rowFields: [NamingField] {
        let ordered = orderedFields
        return ordered + NamingField.allCases.filter { !ordered.contains($0) }
    }

    private func fieldRow(_ field: NamingField) -> some View {
        let ordered = orderedFields
        let index = ordered.firstIndex(of: field)
        return HStack(spacing: 8) {
            Toggle(
                field.title,
                isOn: Binding(get: { orderedFields.contains(field) }, set: { update(field, include: $0) })
            )
            .toggleStyle(.checkbox)
            .disabled(index != nil && ordered.count == 1)
            Spacer()
            if let index {
                moveButton(field, offset: -1, enabled: index > 0)
                moveButton(field, offset: 1, enabled: index < ordered.count - 1)
            }
        }
        .disabled(inheritsStandard)
    }

    private func moveButton(_ field: NamingField, offset: Int, enabled: Bool) -> some View {
        let description = offset < 0 ? L("%@ nach oben verschieben", field.title) : L("%@ nach unten verschieben", field.title)
        return Button {
            move(field, by: offset)
        } label: {
            Image(systemName: offset < 0 ? "chevron.up" : "chevron.down")
                .frame(width: 20)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(description)
        .help(description)
        .disabled(!enabled)
    }

    private func toggleInheritance() {
        if inheritsStandard {
            draft.overrides[kind.rawValue] = draft.fields
        } else {
            draft.overrides.removeValue(forKey: kind.rawValue)
        }
    }

    private func update(_ field: NamingField, include: Bool) {
        var fields = orderedFields
        if include {
            if !fields.contains(field) { fields.append(field) }
        } else if fields.count > 1 {
            fields.removeAll { $0 == field }
        }
        setFields(fields)
    }

    private func move(_ field: NamingField, by offset: Int) {
        var fields = orderedFields
        guard let index = fields.firstIndex(of: field), fields.indices.contains(index + offset) else { return }
        fields.swapAt(index, index + offset)
        setFields(fields)
    }

    private func setFields(_ fields: [NamingField]) {
        if kind == .general {
            draft.fields = fields
        } else if !inheritsStandard {
            draft.overrides[kind.rawValue] = fields
        }
    }

    private func save() {
        desk.change { $0.naming = draft }
        guard desk.preferences.naming == draft else {
            issue = L("Die Dateinamenvorlage konnte nicht gespeichert werden.")
            return
        }
        dismiss()
    }
}
