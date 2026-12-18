import ScanCore
import SwiftUI

struct Overview: View {
    let desk: Desk
    @Binding var showBatch: Bool
    @State private var trial = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if desk.items.isEmpty && !desk.paused && desk.watchError == nil && desk.error == nil {
                    welcome
                } else {
                    FilingStatus(desk: desk, compact: false) {}
                }
                RepeatNotice(desk: desk) {}
                RecentFilings(desk: desk, compact: false) {}
                SetupRoutes(desk: desk)
                if desk.items.isEmpty {
                    Button {
                        desk.importPDFs()
                    } label: {
                        Label(L("PDF hierher ziehen oder auswählen"), systemImage: "doc.badge.plus")
                            .frame(maxWidth: .infinity, minHeight: 64)
                            .foregroundStyle(.secondary)
                            .background {
                                RoundedRectangle(cornerRadius: 12).stroke(.tertiary, style: StrokeStyle(dash: [5, 4]))
                            }
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 28).padding(.vertical, 12)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 16) {
                Button(L("Probelauf"), systemImage: "play.circle") { trial = true }
                Spacer()
                Menu(L("Importieren"), systemImage: "plus") {
                    Button(L("PDF importieren …"), systemImage: "doc.badge.plus") { desk.importPDFs() }.keyboardShortcut("o")
                    Button(L("Ordner importieren …"), systemImage: "folder.badge.plus") { showBatch = true }
                }.fixedSize()
            }.buttonStyle(.borderless).padding(.horizontal, 28).padding(.vertical, 16)
                .background(.bar)
        }
        .sheet(isPresented: $trial) { TrialView() }
    }
    private var welcomeDetail: String {
        if desk.preferences.folders.isEmpty {
            return L("Lege einen Zielordner an oder wähle einen vorhandenen. ScanDrop fragt vor der Ablage nach.")
        }
        if desk.activeRules.isEmpty && desk.preferences.learnedFiling != true {
            return L("Der Eingang wird überwacht. Du kannst jede Ablage bestätigen oder eine Regel einrichten.")
        }
        return L("Passende Scans landen direkt im Zielordner. Wenn etwas unklar ist, fragt ScanDrop nach.")
    }

    private var welcome: some View {
        HStack(spacing: 24) {
            FolderMark()
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Deine Scan-Ablage")).font(.system(size: 24, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Text(welcomeDetail)
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(.vertical, 8)
    }
}

struct FilingStatus: View {
    let desk: Desk
    let compact: Bool
    let present: () -> Void

    private var title: String {
        if desk.error != nil { return L("Hinweis prüfen") }
        if !desk.paused && desk.watchError != nil { return L("Eingang prüfen") }
        if desk.paused { return L("Empfang pausiert") }
        if desk.pending == 1 { return L("Ein Scan braucht dich") }
        if desk.pending > 1 { return L("%lld Scans brauchen dich", desk.pending) }
        if desk.busy { return L("Scan wird verarbeitet") }
        if desk.preferences.folders.isEmpty { return L("Wohin mit deinen Scans?") }
        return L("Alles erledigt")
    }

    private var detail: String {
        if let message = desk.error { return message }
        if let message = desk.watchError, !desk.paused { return message }
        if desk.paused { return L("Neue PDFs warten im Eingangsordner.") }
        if let item = desk.nextReview {
            if item.stage == .failed { return L("Die Datei „%@“ konnte nicht verarbeitet werden.", item.name) }
            if item.suspectedRepeat { return L("„%@“ ist möglicherweise ein Duplikat.", item.name) }
            if let issue = item.issue { return issue }
            if let target = desk.suggestion(item), let folder = desk.preferences.folders.first(where: { $0.id == target }) {
                return L("„%@“ passt zu „%@“. Stimmt das?", item.name, folder.location.lastPathComponent)
            }
            return L("Für „%@“ fehlt noch der Zielordner.", item.name)
        }
        if desk.busy { return L("Die Verarbeitung läuft lokal auf diesem Mac.") }
        if desk.preferences.folders.isEmpty {
            return L("Wähle zuerst einen Zielordner. Du kannst später weitere hinzufügen und die Ablage automatisieren.")
        }
        if desk.activeRules.isEmpty && desk.preferences.learnedFiling != true {
            return L("Der Eingang wird überwacht. Du bestätigst jede Ablage.")
        }
        return L("Passende Scans werden automatisch abgelegt. Alles andere bleibt zur Prüfung hier.")
    }

    var body: some View {
        let copy = detail
        VStack(alignment: .leading, spacing: compact ? 12 : 16) {
            HStack(spacing: compact ? 12 : 20) {
                if !compact { FolderMark() }
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.system(size: compact ? 17 : 24, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    Text(copy).foregroundStyle(.secondary).lineLimit(compact ? 3 : 4)
                        .fixedSize(horizontal: false, vertical: true).help(copy)
                }
                Spacer(minLength: 0)
                if desk.busy { ProgressView().controlSize(.small) }
            }
            HStack {
                action.controlSize(.large).buttonStyle(.glassProminent)
                if desk.pending > 0 && (desk.error != nil || desk.watchError != nil || desk.paused) {
                    Button(L("Scans prüfen")) {
                        desk.navigate(.inbox); present()
                    }.buttonStyle(.link)
                }
            }
        }
    }

    @ViewBuilder private var action: some View {
        if desk.error != nil || (!desk.paused && desk.watchError != nil) {
            Button(L("Details anzeigen")) {
                desk.settings(.scanner); present()
            }
        } else if desk.paused {
            Button(L("Empfang fortsetzen"), systemImage: "play.fill") { desk.paused = false }
        } else if desk.pending > 0 {
            Button(L("Jetzt prüfen"), systemImage: "doc.viewfinder") {
                desk.navigate(.inbox); present()
            }
        } else if desk.preferences.folders.isEmpty {
            Button(L("Ordner einrichten"), systemImage: "folder.badge.plus") {
                desk.settings(.folders); present()
            }
        }
    }
}

struct FolderRoutes: View {
    let desk: Desk
    let compact: Bool
    let present: () -> Void
    private var limit: Int { compact ? 3 : 5 }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button(L("Scanner"), systemImage: "scanner") {
                    desk.settings(.scanner); present()
                }.buttonStyle(.link)
                Spacer()
                Button(L("Ordner verwalten")) {
                    desk.settings(.folders); present()
                }.buttonStyle(.link)
            }
            VStack(spacing: 0) {
                path(desk.preferences.inbox, input: true, automatic: false)
                ForEach(desk.preferences.folders.prefix(limit)) { folder in
                    Divider().padding(.leading, 42)
                    path(folder.location, input: false, automatic: desk.activeRules.contains(folder.id))
                }
            }
            .background(.quaternary.opacity(0.42), in: .rect(cornerRadius: 12))
            if desk.preferences.folders.count > limit {
                Button(L("Alle %lld Zielordner", desk.preferences.folders.count)) {
                    desk.settings(.folders); present()
                }
                .buttonStyle(.link)
            }

        }
    }

    private func path(_ location: URL, input: Bool, automatic: Bool) -> some View {
        let duplicate = desk.preferences.folders.contains {
            $0.location != location && $0.location.lastPathComponent == location.lastPathComponent
        }
        let label = duplicate ? location.path(percentEncoded: false) : location.lastPathComponent
        return Button {
            desk.reveal(location)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: input ? "tray.and.arrow.down" : "folder.fill")
                    .font(.system(size: 16)).frame(width: 20).foregroundStyle(Color.scan)
                Text(label).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                Text(input ? L("Eingang") : automatic ? L("Automatisch") : L("Ziel")).font(.caption).foregroundStyle(.secondary)
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.tertiary)
            }.padding(.horizontal, 12).frame(height: compact ? 36 : 42).contentShape(Rectangle())
        }.buttonStyle(.plain).help(L("Im Finder öffnen · ") + location.path(percentEncoded: false))
    }
}

private struct FolderMark: View {
    var body: some View {
        ZStack {
            Image(systemName: "folder.fill").font(.system(size: 78)).foregroundStyle(Color.scan)
            RoundedRectangle(cornerRadius: 5)
                .fill(Color(nsColor: .textBackgroundColor))
                .frame(width: 51, height: 57)
                .overlay {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach([20, 33, 28, 32], id: \.self) { length in
                            Capsule().fill(Color.scan.opacity(0.5)).frame(width: CGFloat(length), height: 3)
                        }
                    }
                }
                .shadow(color: .black.opacity(0.1), radius: 8, y: 3)
                .rotationEffect(.degrees(-8)).offset(y: -8)
            RoundedRectangle(cornerRadius: 7)
                .fill(Color.scan.gradient)
                .overlay(alignment: .top) { Capsule().fill(.white.opacity(0.55)).frame(height: 1) }
                .frame(width: 85, height: 36).offset(y: 14)
        }.frame(width: 92, height: 90).accessibilityHidden(true)
    }
}
