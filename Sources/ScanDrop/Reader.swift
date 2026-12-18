import PDFKit
import ScanCore
import SwiftUI

struct Reader: View {
    @Bindable var desk: Desk
    let item: Receipt
    @State private var destination = ""
    @State private var suggestedDestination: String?
    @State private var name = ""
    @State private var remember = false
    @State private var count = ""
    @State private var showText = false
    @State private var pageText = ""
    @State private var showDetails = false
    @State private var creating = false

    private var locked: Bool { desk.filing || desk.analyzing.contains(item.id) }
    private var preview: URL { desk.store.file(item.id, "searchable.pdf") }
    private var original: URL { desk.store.file(item.id, "original.pdf") }
    private var mismatch: Bool { !count.isEmpty && Int(count) != item.pages }
    private var folder: Folder? { desk.preferences.folders.first { $0.id == destination } }

    private var title: String {
        switch item.stage {
        case .waiting: L("Scan wartet")
        case .processing: L("Scan wird vorbereitet")
        case .failed: L("Scan prüfen")
        case .review: L("Scan ablegen")
        case .filed: L("Scan abgelegt")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ReaderHeader(title: title, item: item, editedName: name)
            switch item.stage {
            case .waiting, .processing:
                preparation
            case .failed:
                failure
            case .filed, .review:
                pages
                ReaderWarnings(
                    item: item, mismatch: mismatch, count: count, analyzing: desk.analyzing.contains(item.id)
                ) { showDetails = true }
                if item.archiveIssue != nil && desk.preferences.originalArchive != nil && item.stage == .review {
                    Button(L("Archivkopie erneut erstellen")) { Task { await desk.retryArchive(item.id) } }
                        .disabled(locked)
                }
                if item.stage == .review && item.setAside == true {
                    HStack(spacing: 12) {
                        detailsButton
                        Button(L("Wieder prüfen")) { desk.toggleSetAside(item.id) }.disabled(locked)
                    }
                } else if item.stage == .review {
                    filingControls
                } else {
                    output
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear(perform: setup)
        .onChange(of: item.stage) { _, _ in setup() }
        .task(id: "\(item.id)-\(item.stage)-\(desk.searchPage)-\(showText)") {
            if showText { loadText() }
        }
        .sheet(isPresented: $creating) {
            DestinationCreator(desk: desk) { destination = $0.id }
        }
        .sheet(isPresented: $showDetails) {
            ReaderDetails(desk: desk, item: item, name: $name, count: $count, showText: $showText) { page in
                showText = false
                desk.searchPage = page
            }
        }
    }

    private var preparation: some View {
        VStack(spacing: 12) {
            if item.stage == .processing {
                ProgressView(L("Text wird erkannt …"))
            } else {
                Label(L("Wartet auf Verarbeitung"), systemImage: "clock")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var failure: some View {
        ContentUnavailableView {
            Label(L("Scan konnte nicht verarbeitet werden"), systemImage: "exclamationmark.triangle")
        } description: {
            Text(item.issue ?? L("Unvollständige PDF"))
        } actions: {
            Button(L("Erneut versuchen")) { desk.retry(item) }
                .buttonStyle(.glassProminent)
            if item.pages > 0 {
                Button(L("Original öffnen")) { NSWorkspace.shared.open(original) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var pages: some View {
        VStack(spacing: 0) {
            PreviewSurface(url: preview, page: desk.searchPage, showText: showText, pageText: pageText)
                .frame(minHeight: 100, maxHeight: .infinity)
            Divider()
            HStack(spacing: 12) {
                pageButton(L("Vorherige Seite"), symbol: "chevron.left", offset: -1)
                    .disabled(desk.searchPage <= 1)
                Text(L("Seite %lld von %lld", desk.searchPage, item.pages))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                pageButton(L("Nächste Seite"), symbol: "chevron.right", offset: 1)
                    .disabled(desk.searchPage >= item.pages)
                if let sourcePage = item.sourcePage(at: desk.searchPage) {
                    Text(L("Original: Seite %lld", sourcePage))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    NSWorkspace.shared.open(preview)
                } label: {
                    Label(L("PDF öffnen"), systemImage: "arrow.up.right.square")
                        .labelStyle(.iconOnly)
                }
                .accessibilityLabel(L("PDF öffnen"))
                .help(L("PDF öffnen"))
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 12)
            .frame(height: 32)
        }
        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 12))
        .clipShape(.rect(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary)
                .allowsHitTesting(false)
        }
    }

    private func pageButton(_ title: String, symbol: String, offset: Int) -> some View {
        Button {
            desk.searchPage += offset
        } label: {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(minWidth: 22, minHeight: 22)
        }
        .accessibilityLabel(title)
        .help(title)
    }

    private var filingControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            ReaderDestination(
                folders: desk.preferences.folders, folder: folder,
                isSuggestion: suggestedDestination != nil && suggestedDestination == destination,
                destination: $destination, createFolder: { creating = true }
            ) {
                if let id = desk.addFolder() { destination = id }
            }
            .disabled(locked)

            HStack(spacing: 12) {
                detailsButton
                if item.suspectedRepeat {
                    Button(L("Nicht ablegen")) { desk.toggleSetAside(item.id) }
                        .help(L("Im Verlauf behalten, ohne eine weitere Datei abzulegen.")).disabled(locked)
                }
                Toggle(L("Zuordnung merken"), isOn: $remember)
                    .toggleStyle(.checkbox)
                    .help(L("Merkt sich diese Wahl für künftige Vorschläge."))
                    .disabled(locked || item.suspectedRepeat || item.issue != nil)
                Spacer()
                Button(action: file) {
                    if desk.filing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label(L("Ablegen"), systemImage: "arrow.down.to.line")
                    }
                }
                .accessibilityLabel(desk.filing ? L("Wird abgelegt") : L("Ablegen"))
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(
                    locked || (item.archiveIssue != nil && desk.preferences.originalArchive != nil) || mismatch
                        || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || folder == nil)
            }
        }
    }

    private var detailsButton: some View {
        Button {
            showDetails = true
        } label: {
            Label(L("Details"), systemImage: "ellipsis.circle")
        }
        .buttonStyle(.borderless)
    }

    private var output: some View {
        HStack(spacing: 12) {
            detailsButton
            Spacer()
            if let url = item.exported {
                VStack(alignment: .trailing, spacing: 4) {
                    Text(item.filingExplanation)
                        .font(.caption).foregroundStyle(.secondary)
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } label: {
                        Label(url.deletingLastPathComponent().lastPathComponent, systemImage: "folder")
                            .lineLimit(1)
                    }
                    .buttonStyle(.link)
                    .help(url.path)
                    .accessibilityHint(L("Im Finder zeigen"))
                }
            }
        }
    }

    private func setup() {
        name = item.proposedName(desk.preferences)
        suggestedDestination = item.stage == .review ? desk.suggestion(item) : nil
        destination = suggestedDestination ?? ""
        count = item.expected.map(String.init) ?? ""
        remember = !item.suspectedRepeat && item.issue == nil
    }

    private func file() {
        var copy = item
        copy.expected = Int(count)
        desk.file(copy, folderID: destination, name: name, remember: remember)
    }

    private func loadText() {
        pageText = ""
        guard item.pages > 0 else { return }
        do {
            let pages = try desk.store.pages(item.id)
            guard pages.indices.contains(desk.searchPage - 1) else { return }
            pageText = pages[desk.searchPage - 1]
        } catch { desk.error = error.localizedDescription }
    }
}

private struct PreviewSurface: View {
    let url: URL
    let page: Int
    let showText: Bool
    let pageText: String

    var body: some View {
        if showText {
            ScrollView {
                Text(pageText.isEmpty ? L("Auf dieser Seite wurde kein Text erkannt.") : pageText)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
        } else {
            PageView(url: url, page: page)
                .padding(8)
        }
    }
}

struct PageView: NSViewRepresentable {
    let url: URL
    let page: Int

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePage
        view.autoScales = true
        view.document = PDFDocument(url: url)
        view.backgroundColor = .clear
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        if let target = view.document?.page(at: page - 1), view.currentPage !== target { view.go(to: target) }
    }
}
