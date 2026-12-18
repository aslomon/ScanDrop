import ScanCore
import AppKit
import ServiceManagement
import SwiftUI
import UserNotifications

enum SettingsPage: String, CaseIterable {
    case scanner, folders, automation, models, system

    var title: String {
        switch self {
        case .scanner: L("Scanner")
        case .folders: L("Ordner")
        case .automation: L("Regeln")
        case .models: L("Modelle")
        case .system: L("System")
        }
    }
}

struct PreferencesView: View {
    @Bindable var desk: Desk
    private enum Provider { case local, catalog, cloud }
    @State private var provider = Provider.local
    @State private var macDiscovery = MacScannerDiscovery()
    var body: some View {
        VStack(spacing: 0) {
            Picker(L("Einstellungen"), selection: $desk.settingsPage) {
                ForEach(SettingsPage.allCases, id: \.self) { page in
                    Text(page.title).tag(page)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(maxWidth: 620)
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 8)

            Form {
                switch desk.settingsPage {
                case .scanner:
                    ScannerSetup(desk: desk, macDiscovery: macDiscovery)
                case .folders:
                    FoldersSettings(desk: desk)
                case .automation:
                    LearnedFilingSection(desk: desk)
                    NamingSettings(desk: desk)
                    FilingRules(desk: desk)
                case .models:
                    Picker(L("Anbieter"), selection: $provider) {
                        Label(L("Auf diesem Mac"), systemImage: "desktopcomputer").tag(Provider.local)
                        Text(L("Modellkatalog")).tag(Provider.catalog)
                        Label("OpenAI API", systemImage: "cloud").tag(Provider.cloud)
                    }.pickerStyle(.segmented).labelsHidden()
                    if provider == .cloud {
                        OpenAISettings(desk: desk)
                    } else {
                        AISettings(desk: desk, catalog: provider == .catalog)
                        if provider == .local {
                            FieldSettings(desk: desk)
                            analysisSection
                        }
                    }
                case .system:
                    SystemSettings(desk: desk)
                }
            }
            .formStyle(.grouped)
            .id(desk.settingsPage)
            // A Form can mount and unmount individual rows as device results change.
            // Keep the Image Capture session alive for the lifetime of the scanner tab.
            .onAppear { updateDiscovery() }
            .onChange(of: desk.settingsPage) { updateDiscovery() }
            .onChange(of: desk.preferences.networkDiscovery) { updateDiscovery() }
            .onDisappear { macDiscovery.stop() }
        }
    }

    private func updateDiscovery() {
        if desk.settingsPage == .scanner {
            macDiscovery.start(includeNetwork: desk.preferences.networkDiscovery == true)
        } else {
            macDiscovery.stop()
        }
    }

    private var analysisSection: some View {
        Section {
            Toggle(
                L("Neue Dokumente automatisch analysieren"),
                isOn: Binding(
                    get: { desk.preferences.autoAnalyze },
                    set: { value in desk.change { $0.autoAnalyze = value } }
                ))
        } header: {
            Text(L("Analyse"))
        } footer: {
            Text(L("Verwendet die gespeicherten Modelle für neue Scans. Bereits verarbeitete Dokumente bleiben unverändert."))
        }
    }

}

@MainActor
func revealFolder(_ location: URL, desk: Desk) {
    if !NSWorkspace.shared.open(location) {
        desk.error = L("Der Ordner konnte im Finder nicht geöffnet werden.")
    }
}

private struct SystemSettings: View {
    let desk: Desk
    @Environment(\.scenePhase) private var scenePhase
    @State private var loginStatus: SMAppService.Status = .notRegistered
    @AppStorage(AppLanguage.preference) private var language = AppLanguage.system.rawValue
    @State private var notifications: UNAuthorizationStatus?
    var body: some View {
        Section {
            HStack(spacing: 12) {
                FolderSettingsIcon(symbol: "tray.full")
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Schnellablage")).font(.system(size: 17, weight: .semibold))
                    Text(desk.pending > 0 ? pendingTitle(desk.pending) : L("Alles erledigt"))
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                if desk.pending == 0 {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.scan).font(.title2)
                }
            }.padding(.vertical, 4)
            AlertPreferences(desk: desk)
            if desk.preferences.alertStyle == .system { notificationStatus }
        } footer: {
            if (desk.preferences.alertStyle ?? .interactive) == .interactive {
                Text(
                    desk.preferences.showAlertPreview == false
                        ? L("Der Seiteninhalt bleibt bis zum Öffnen verborgen.")
                        : L("Vorschauen sind auch für andere am Bildschirm sichtbar."))
            }
        }
        Section {
            Toggle(
                L("Bei der Anmeldung öffnen"),
                isOn: Binding(
                    get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                    set: { setLogin($0) }
                ))
            if loginStatus == .requiresApproval {
                Button(L("Anmeldeobjekte öffnen …")) { SMAppService.openSystemSettingsLoginItems() }
            }
            Picker(L("Sprache"), selection: $language) {
                ForEach(AppLanguage.allCases, id: \.rawValue) { option in
                    Text(option.name).tag(option.rawValue)
                }
            }
        } header: {
            Text(L("Start und Sprache"))
        } footer: {
            Text(L("Gilt für ScanDrop und neue Zusammenfassungen. Dokumente und frühere Ergebnisse bleiben unverändert."))
        }
        .task(id: scenePhase) {
            loginStatus = SMAppService.mainApp.status
            notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        }
    }

    private var notificationStatus: some View {
        LabeledContent(L("Scan-Mitteilungen")) {
            switch notifications {
            case .authorized, .provisional, .ephemeral:
                Text(L("Erlaubt")).foregroundStyle(.secondary)
            case .denied:
                Text(L("In den macOS-Mitteilungseinstellungen deaktiviert")).foregroundStyle(.secondary)
            case .notDetermined:
                Button(L("Erlauben …")) { Task { await requestNotifications() } }
            default:
                Text(L("Wird geprüft …")).foregroundStyle(.secondary)
            }
        }
    }

    private func setLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled { try service.register() } else { try service.unregister() }
        } catch { desk.error = L("Anmeldeobjekt: ") + error.localizedDescription }
        loginStatus = service.status
    }

    private func requestNotifications() async {
        let center = UNUserNotificationCenter.current()
        do { _ = try await center.requestAuthorization(options: [.alert]) } catch {
            desk.error = L("Mitteilungen: ") + error.localizedDescription
        }
        notifications = await center.notificationSettings().authorizationStatus
    }
}
