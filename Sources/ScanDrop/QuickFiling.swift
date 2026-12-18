import ScanCore
import SwiftUI

struct QuickFiling: View {
    static let panelWidth: CGFloat = 396
    static let panelHeight: CGFloat = 420

    let desk: Desk
    let arrival: Receipt
    let openedFromMenu: Bool
    @State private var revealed = false
    @State private var selectedFolder: String?
    @State private var remember = true
    @State private var submitted = false
    @State private var zoomed = false
    @AppStorage(AppLanguage.preference) private var language = AppLanguage.system.rawValue

    private var live: Receipt? { desk.items.first { $0.id == arrival.id } }
    private var item: Receipt { live ?? arrival }
    private var showPreview: Bool { desk.preferences.showAlertPreview != false || revealed || openedFromMenu }
    private var hasPage: Bool { item.pages > 0 && item.repeatOf == nil }
    private var folders: [Folder] { desk.preferences.folders }
    private var folder: Folder? {
        let preferred = selectedFolder ?? desk.suggestion(item) ?? (folders.count == 1 ? folders.first?.id : nil)
        return folders.first { $0.id == preferred }
    }

    private var eligible: Bool {
        guard let live, arrival.stage == .review, live.stage == .review, live.isPending,
            let hash = arrival.derivativeHash, live.derivativeHash == hash
        else { return false }
        return live.repeatOf == nil && !live.suspectedRepeat && live.issue == nil && live.archiveIssue == nil
            && live.setupCheck != true && live.pages > 0 && (live.expected == nil || live.expected == live.pages)
            && !folders.isEmpty && desk.publicationBlock(live) == nil
    }

    private var canFile: Bool {
        eligible && showPreview && folder != nil && !desk.filing && !desk.analyzing.contains(item.id) && !submitted
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            preview
            status
            Spacer(minLength: 0)
            actions
        }
        .padding(16)
        .frame(width: Self.panelWidth, height: Self.panelHeight, alignment: .topLeading)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
        .id(language)
        .onHover { if $0 { desk.alerts.hold(item.id) } }
        .onChange(of: desk.filing) {
            guard submitted, !desk.filing else { return }
            submitted = false
            if item.stage == .filed { desk.alerts.dismiss(item.id) } else { desk.alerts.open(item.id) }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Label(L("Schnellablage"), systemImage: "doc.viewfinder")
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.scan)
            Spacer(minLength: 4)
            if desk.pending > 0 {
                Text(pendingTitle(desk.pending))
                    .font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .lineLimit(1).foregroundStyle(.secondary)
            }
            Button(L("Schließen"), systemImage: "xmark.circle.fill") { desk.alerts.clear() }
                .buttonStyle(.plain).labelStyle(.iconOnly).foregroundStyle(.secondary)
                .disabled(submitted)
        }
    }

    private var preview: some View {
        Button {
            if showPreview { zoomed.toggle() }
            revealed = true
            desk.alerts.focus(item.id) { right in
                guard !submitted else { return }
                if right { confirm() } else { desk.alerts.dismiss(item.id) }
            }
        } label: {
            if showPreview && hasPage {
                QuickFilingPreview(url: desk.store.file(item.id, "searchable.pdf"), page: item.previewPage, zoomed: zoomed)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: hasPage ? "eye.slash" : "doc.viewfinder")
                        .font(.system(size: 28, weight: .light)).foregroundStyle(Color.scan)
                    if hasPage { Text(L("Vorschau zeigen")).font(.system(size: 13, weight: .medium)) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .buttonStyle(.plain)
        .frame(height: 200)
        .frame(maxWidth: .infinity)
        .background(Color.scan.opacity(0.08), in: .rect(cornerRadius: 12))
        .accessibilityLabel(showPreview ? L("Seitenvorschau") : L("Vorschau zeigen"))
        .disabled(!hasPage || submitted)
        .help(L("Klicken zum Zoomen · ← Später · → Ablegen"))
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(statusTitle)
                    .font(.system(size: 15, weight: .semibold)).lineLimit(2)
                Spacer(minLength: 0)
                if submitted || desk.analyzing.contains(item.id) { ProgressView().controlSize(.small) }
            }
            if eligible && showPreview {
                Text(item.proposedName(desk.preferences)).font(.caption).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(.secondary)
                folderMenu
                Toggle(L("Zuordnung merken"), isOn: $remember).toggleStyle(.checkbox)
                    .font(.system(size: 11)).disabled(submitted)
            } else if !eligible && item.stage == .review && !item.suspectedRepeat && item.repeatOf == nil {
                Label(L("Im Dokument prüfen"), systemImage: "exclamationmark.circle")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
    }

    private var statusTitle: String {
        if eligible && desk.analyzing.contains(item.id) { return L("Lokale Analyse läuft …") }
        return openedFromMenu && eligible ? pageCount : item.alertTitle
    }

    private var pageCount: String { item.pages == 1 ? L("1 Seite") : L("%lld Seiten", item.pages) }

    private var folderMenu: some View {
        Menu {
            ForEach(folders) { candidate in
                Button {
                    selectedFolder = candidate.id
                } label: {
                    if folder?.id == candidate.id {
                        Label(folderTitle(candidate), systemImage: "checkmark")
                    } else {
                        Text(folderTitle(candidate))
                    }
                }
            }
        } label: {
            Label(folder.map(folderTitle) ?? L("Ordner auswählen"), systemImage: "folder")
                .lineLimit(1).truncationMode(.middle)
        }
        .accessibilityHint(L("Zielordner auswählen"))
        .disabled(submitted)
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button(L("Später"), systemImage: "arrow.left") { desk.alerts.dismiss(item.id) }
                .buttonStyle(.bordered).disabled(submitted)
            Spacer(minLength: 0)
            Menu(L("Weitere Aktionen"), systemImage: "ellipsis") {
                Button(L("Öffnen")) { desk.alerts.open(item.id) }
                if item.stage == .review && item.isPending && item.repeatOf == nil {
                    Button(L("Nicht ablegen")) {
                        if desk.setAsideFromPanel(item.id) { desk.alerts.dismiss(item.id) }
                    }.disabled(desk.filing || desk.analyzing.contains(item.id))
                }
            }
            .labelStyle(.iconOnly).menuIndicator(.hidden).fixedSize()
            .disabled(submitted)
            primaryAction
        }
    }

    private var primaryAction: some View {
        Group {
            if eligible && showPreview {
                Button(action: confirm) {
                    HStack(spacing: 6) {
                        Text(L("Ablegen"))
                        Image(systemName: "arrow.right").accessibilityHidden(true)
                    }
                }
                .disabled(!canFile)
            } else if eligible {
                Button(L("Vorschau zeigen")) {
                    desk.alerts.hold(item.id); revealed = true
                }
            } else {
                Button(item.stage == .filed ? L("Öffnen") : L("Prüfen")) { desk.alerts.open(item.id) }
            }
        }
        .buttonStyle(.borderedProminent)
    }

    private func folderTitle(_ candidate: Folder) -> String {
        let name = candidate.location.lastPathComponent
        return folders.contains { $0.id != candidate.id && $0.location.lastPathComponent == name }
            ? candidate.location.path(percentEncoded: false) : name
    }

    private func confirm() {
        guard canFile, let live, let folder else { return }
        desk.alerts.hold(live.id)
        submitted = true
        desk.publishConfirmed(live, folderID: folder.id, name: live.proposedName(desk.preferences), remember: remember)
        if !desk.filing {
            submitted = false
            desk.alerts.open(live.id)
        }
    }
}

func pendingTitle(_ count: Int) -> String {
    count == 1 ? L("1 Scan wartet") : L("%lld Scans warten", count)
}
