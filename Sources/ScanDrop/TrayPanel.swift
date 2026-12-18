import ScanCore
import SwiftUI

struct TrayPanel: View {
    let desk: Desk
    var pinned = false
    @Environment(\.openWindow) private var openWindow

    private func present() {
        openWindow(id: "desk")
        NSApp.activate(ignoringOtherApps: true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("ScanDrop", systemImage: "doc.viewfinder").font(.headline).foregroundStyle(Color.scan)
                Spacer()
                Button(L("Einstellungen"), systemImage: "gearshape") {
                    desk.settings(.folders); present()
                }
                .help(L("Einstellungen")).labelStyle(.iconOnly)
                Menu(L("Weitere Aktionen"), systemImage: "ellipsis") {
                    if !pinned {
                        Button(L("Kompaktansicht anheften")) { openWindow(id: "compact") }
                    }
                    Button(desk.paused ? L("Empfang fortsetzen") : L("Empfang pausieren")) { desk.paused.toggle() }
                    ScanModePicker(desk: desk)
                    Button(L("Scanner …")) {
                        desk.settings(.scanner); present()
                    }
                    Button(L("Ablageregeln …")) {
                        desk.settings(.automation); present()
                    }
                    Button(L("Modelle …")) {
                        desk.settings(.models); present()
                    }
                    Divider()
                    Button(L("ScanDrop beenden")) { NSApp.terminate(nil) }.keyboardShortcut("q")
                }.menuIndicator(.hidden).labelStyle(.iconOnly).fixedSize().help(L("Weitere Aktionen"))
            }.buttonStyle(.borderless)
            FilingStatus(desk: desk, compact: true, present: present)
            if desk.pending > 0 {
                Button(L("Schnellablage"), systemImage: "tray.full") { desk.alerts.presentPending(desk: desk) }
                    .buttonStyle(.borderless)
                    .help(L("Schnellablage anzeigen"))
            }
            RepeatNotice(desk: desk, present: present)
            RecentFilings(desk: desk, compact: true, present: present)
            FolderRoutes(desk: desk, compact: true, present: present)
            Divider()
            HStack {
                Button(L("Übersicht"), systemImage: "macwindow") {
                    desk.navigate(.overview); present()
                }
                Spacer()
                Button(L("Verlauf"), systemImage: "magnifyingglass") {
                    desk.navigate(.all); present()
                }
            }.buttonStyle(.borderless)
        }
        .padding(18).frame(width: 352)
    }
}
