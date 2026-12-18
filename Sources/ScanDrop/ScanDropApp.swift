import ScanCore
import AppKit
import SwiftUI

@main
struct ScanDropApp: App {
    @Environment(\.openWindow) private var openWindow
    @State private var desk: Desk?
    @AppStorage(AppLanguage.preference) private var language = AppLanguage.system.rawValue
    private let startupError: String?
    private let showOnLaunch: Bool

    init() {
        umask(0o077)
        do {
            let session = try Desk()
            _desk = State(initialValue: session)
            startupError = nil
            showOnLaunch = session.preferences.folders.isEmpty || session.error != nil
            session.alerts.connect(session)
            session.start()
        } catch {
            startupError = error.localizedDescription
            showOnLaunch = true
        }
    }

    var body: some Scene {
        Window("ScanDrop", id: "desk") {
            if let desk {
                DeskView(desk: desk)
                    .environment(\.locale, AppLanguage.locale)
                    .id(language)
                    .frame(minWidth: 560, minHeight: 510)
                    .tint(Color.scan)
                    .onOpenURL { desk.route($0) }
                    .onAppear { NSApp.activate(ignoringOtherApps: true) }
            } else {
                ContentUnavailableView(
                    L("Bibliothek nicht verfügbar"), systemImage: "externaldrive.badge.exclamationmark",
                    description: Text(startupError ?? L("Bitte Speicherort prüfen.")))
            }
        }
        .onChange(of: desk?.showReceiptRequest) {
            openWindow(id: "desk")
            NSApp.activate(ignoringOtherApps: true)
        }
        .defaultLaunchBehavior(showOnLaunch ? .presented : .suppressed)
        .restorationBehavior(.disabled)
        .defaultSize(width: 640, height: 610)
        .windowToolbarStyle(.unified)
        .handlesExternalEvents(matching: ["overview", "review", "history", "folders", "scanner", "rules", "models", "system"])
        Window("ScanDrop", id: "compact") {
            if let desk {
                TrayPanel(desk: desk, pinned: true)
                    .environment(\.locale, AppLanguage.locale)
                    .id(language)
                    .tint(Color.scan)
                    .onOpenURL { _ in NSApp.activate(ignoringOtherApps: true) }
            }
        }
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .windowLevel(.floating)
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .handlesExternalEvents(matching: ["compact"])
        MenuBarExtra {
            if let desk {
                TrayPanel(desk: desk).tint(Color.scan)
                    .environment(\.locale, AppLanguage.locale)
                    .id(language)
            } else {
                VStack {
                    Text(startupError ?? L("Bibliothek nicht verfügbar"))
                    Button(L("Beenden")) { NSApp.terminate(nil) }
                }.frame(width: 300).padding()
            }
        } label: {
            Image(systemName: desk?.menuSymbol ?? "exclamationmark.triangle")
                .accessibilityLabel("ScanDrop")
            if let pending = desk?.pending, pending > 0 { Text("\(pending)") }
        }
        .menuBarExtraStyle(.window)
    }
}

extension Color {
    static let scan = Color(
        nsColor: NSColor(name: nil) { appearance in
            if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
                return NSColor(srgbRed: 0.35, green: 0.85, blue: 0.75, alpha: 1)
            }
            return NSColor(srgbRed: 0.03, green: 0.48, blue: 0.45, alpha: 1)
        })
}
