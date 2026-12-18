import ScanCore
import SwiftUI

struct AddScanner: View {
    let desk: Desk
    let macDiscovery: MacScannerDiscovery
    let selected: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var manual = false
    @State private var brand = ScannerProfile.ricoh
    @State private var model = ScanSnapCatalog.models.first ?? "Anderes Modell"
    @State private var customModel = ""
    @State private var alias = ""
    @State private var detected: ScannerProfile?
    @State private var issue: String?
    private var discovery: ScannerDiscovery { desk.discovery }
    private var custom: Bool { brand != ScannerProfile.ricoh || model == "Anderes Modell" }

    private var selection: ScannerProfile? {
        var choice = detected
        if manual {
            let text = ScannerProfile.clean(custom ? customModel : model)
            guard !text.isEmpty, text.count <= 96 else { return nil }
            let product = brand == ScannerProfile.ricoh ? ScanSnapCatalog.model(in: text) ?? text : text
            choice = ScannerProfile(brand: brand, model: product)
        }
        let nickname = ScannerProfile.clean(alias)
        guard nickname.count <= 48, let value = choice, !value.model.isEmpty, value.model.count <= 96 else { return nil }
        choice?.alias = nickname.isEmpty ? nil : nickname
        return choice
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L("Scanner hinzufügen")).font(.title2.weight(.semibold))
                Spacer()
                Button(L("Abbrechen")) { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(20)
            Picker(L("Geräteauswahl"), selection: $manual) {
                Text(L("Automatisch erkennen")).tag(false)
                Text(L("Marke und Modell")).tag(true)
            }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 20)
            Form {
                if manual { modelFields } else { detectedList }
                if let profile = selection {
                    Section {
                        TextField(L("Eigener Name"), text: $alias, prompt: Text(L("Optional, z. B. Büro")))
                        Text(profile.setupSummary).foregroundStyle(.secondary)
                    } header: {
                        Text(profile.product)
                    }
                } else if !alias.isEmpty {
                    TextField(L("Eigener Name"), text: $alias)
                    if alias.count > 48 { Text(L("Bitte auf 48 Zeichen kürzen.")) }
                }
                if let issue { Text(issue).foregroundStyle(.red) }
            }.formStyle(.grouped)
            Divider()
            HStack {
                Text(L("Dein Eingang und die Einstellungen am Gerät bleiben erhalten."))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(L("In ScanDrop einrichten")) { save() }.keyboardShortcut(.defaultAction)
                    .disabled(selection == nil)
            }.padding(20)
        }
        .frame(width: 520, height: 500)
        .onChange(of: manual) { issue = nil }
        .onAppear { discovery.refreshRegistrations() }
    }

    private var detectedList: some View {
        Group {
            Section {
                NetworkDiscovery(desk: desk)
            } footer: {
                Text(
                    L(
                        "USB und vorhandene ScanSnap-Einträge werden lokal geprüft. Eine Registrierung kann auch von einem ausgeschalteten Gerät stammen."
                    )
                )
            }
            Section(L("Geräte")) {
                ForEach(discovery.registrations, id: \.model) { entry in
                    option(.init(brand: ScannerProfile.ricoh, model: entry.model), note: L("In ScanSnap Home registriert"))
                }
                ForEach(macDiscovery.scanners) { scanner in
                    let device = DiscoveredScanner(
                        id: String(describing: scanner.id), name: scanner.name, transport: L("Digitale Bilder"))
                    option(.suggested(for: device), note: L("Direkt mit dem Mac scannen"))
                }
                ForEach(
                    discovery.devices.filter { device in
                        !macDiscovery.scanners.contains { $0.name.localizedCaseInsensitiveCompare(device.name) == .orderedSame }
                    }
                ) { device in
                    option(.suggested(for: device), note: device.transport)
                }
                if discovery.devices.isEmpty && discovery.registrations.isEmpty && macDiscovery.scanners.isEmpty {
                    Text(L("Noch kein Gerät gefunden. Prüfe den Anschluss oder wähle das Modell selbst."))
                }
                Button(L("Anderes Gerät auswählen …")) { manual = true }
            }
        }
    }

    private func option(_ profile: ScannerProfile, note: String) -> some View {
        Button {
            detected = profile
            issue = nil
        } label: {
            HStack {
                Image(systemName: detected == profile ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(detected == profile ? Color.scan : .secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.product).fontWeight(.medium)
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }.contentShape(.rect)
        }.buttonStyle(.plain)
    }

    private var modelFields: some View {
        Section(L("Gerät")) {
            Picker(L("Marke"), selection: $brand) {
                ForEach(ScannerProfile.brands, id: \.self) { Text($0 == "Andere" ? L("Andere") : $0) }
            }.onChange(of: brand) {
                customModel = ""; issue = nil
            }
            if brand == ScannerProfile.ricoh {
                Picker(L("Modell"), selection: $model) {
                    ForEach(ScanSnapCatalog.models + ["Anderes Modell"], id: \.self) {
                        Text($0 == "Anderes Modell" ? L("Anderes Modell") : $0)
                    }
                }
            }
            if custom {
                HStack {
                    TextField(L("Modell"), text: $customModel, prompt: Text(L("Modellname eingeben")))
                    if brand != ScannerProfile.ricoh && brand != "Andere" {
                        Menu(L("Modell wählen")) {
                            ForEach(ScannerBrands.examples(for: brand), id: \.self) { example in
                                Button(example) { customModel = example }
                            }
                        }.fixedSize()
                    }
                }
                if customModel.count > 96 { Text(L("Modell auf 96 Zeichen kürzen.")).foregroundStyle(.secondary) }
            }
        }
    }

    private func save() {
        guard let selection else { return }
        guard
            !desk.preferences.savedScanners.contains(where: {
                $0 != selection && $0.name.localizedCaseInsensitiveCompare(selection.name) == .orderedSame
            })
        else { issue = L("Dieser Name ist bereits vergeben. Wähle einen eigenen Namen."); return }
        desk.selectScanner(selection)
        if desk.preferences.scanner == selection {
            selected()
            dismiss()
        } else {
            issue = desk.error ?? L("Auswahl konnte nicht gespeichert werden.")
        }
    }
}
