import ScanCore
import SwiftUI

struct ScannerSetup: View {
    let desk: Desk
    @Environment(\.scenePhase) private var phase
    let macDiscovery: MacScannerDiscovery
    @State private var adding = false
    @State private var guideExpanded = false
    @State private var removing = false
    private var profile: ScannerProfile? { desk.preferences.scanner }

    var body: some View {
        Section {
            if let profile {
                current(profile)
                ScannerGuide(desk: desk, profile: profile, expanded: $guideExpanded)
                    .id(profile)
            } else {
                Label(L("Welchen Scanner nutzt du?"), systemImage: "scanner")
                    .font(.headline)
                Text(
                    L(
                        "Wähle ein erkanntes Gerät oder suche nach Marke und Modell. Der PDF-Eingang funktioniert auch ohne Auswahl."
                    )
                )
                .foregroundStyle(.secondary)
                addButton.buttonStyle(.borderedProminent)
            }
        } header: {
            Text(L("Scanner"))
        }
        .onAppear { desk.discovery.refreshRegistrations() }
        .onChange(of: phase) { if phase == .active { desk.discovery.refreshRegistrations() } }
        .sheet(isPresented: $adding) { AddScanner(desk: desk, macDiscovery: macDiscovery) { guideExpanded = true } }
        InboxControls(desk: desk)
        MacScannerSection(desk: desk, discovery: macDiscovery)
        ModeSettings(desk: desk, isScanSnap: profile?.direct == true)
        Section(L("Erkennung")) { NetworkDiscovery(desk: desk) }
    }

    private var addButton: some View {
        Button(L("Scanner hinzufügen …"), systemImage: "plus") { adding = true }
    }

    @ViewBuilder private func current(_ profile: ScannerProfile) -> some View {
        HStack {
            if desk.preferences.savedScanners.count > 1 {
                Menu {
                    ForEach(desk.preferences.savedScanners, id: \.self) { choice in
                        Button {
                            desk.selectScanner(choice)
                        } label: {
                            if choice == profile { Label(choice.name, systemImage: "checkmark") } else { Text(choice.name) }
                        }
                    }
                } label: {
                    Label(profile.name, systemImage: "scanner")
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                Label(profile.name, systemImage: "scanner").font(.headline).lineLimit(2)
            }
            Spacer()
            addButton
            Button(L("Aus Liste entfernen"), systemImage: "minus.circle") { removing = true }
                .labelStyle(.iconOnly).help(L("Aus Liste entfernen"))
                .confirmationDialog(L("„%@“ aus ScanDrop entfernen?", profile.name), isPresented: $removing) {
                    Button(L("Aus Liste entfernen"), role: .destructive) { desk.forgetScanner(profile) }
                } message: {
                    Text(L("Scannerprofile am Gerät, PDFs und der überwachte Ordner bleiben erhalten."))
                }
        }
        if profile.alias != nil { Text(profile.product).foregroundStyle(.secondary) }
        if profile.isSnap, let registration = desk.discovery.registrations.first(where: { $0.model == profile.model }) {
            Text(
                registration.firmware.map { L("In ScanSnap Home registriert · Firmware %@", $0) }
                    ?? L("In ScanSnap Home registriert")
            )
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct NetworkDiscovery: View {
    let desk: Desk
    var body: some View {
        Toggle(
            L("Im lokalen Netzwerk suchen"),
            isOn: Binding(
                get: { desk.preferences.networkDiscovery == true },
                set: { enabled in
                    desk.change { $0.networkDiscovery = enabled }
                    desk.discovery.start(includeNetwork: desk.preferences.networkDiscovery == true)
                }))
        if let message = desk.discovery.message {
            Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        }
    }
}
