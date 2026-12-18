import ScanCore
import SwiftUI

struct DeskView: View {
    @Environment(\.openWindow) private var openWindow
    @Bindable var desk: Desk
    @State private var dropping = false
    @State private var showBatch = false
    @State private var asking = false

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(L(desk.section.rawValue))
            .toolbar { controls }
            .dropDestination(for: URL.self) { urls, _ in
                guard !desk.filing, !urls.isEmpty, urls.count <= BatchPreview.maximumFiles else { return false }
                desk.ingest(urls)
                return true
            } isTargeted: {
                dropping = $0
            }
            .overlay {
                if dropping { RoundedRectangle(cornerRadius: 16).stroke(Color.scan, lineWidth: 3).padding(5) }
            }
            .alert("ScanDrop", isPresented: Binding(get: { desk.error != nil }, set: { if !$0 { desk.error = nil } })) {
                Button("OK") { desk.error = nil }
            } message: {
                Text(desk.error ?? "")
            }
            .sheet(isPresented: $asking) { AskLibrary(desk: desk) }
            .sheet(isPresented: $showBatch) { BatchImport(desk: desk) }
    }

    @ViewBuilder private var content: some View {
        switch desk.section {
        case .overview: Overview(desk: desk, showBatch: $showBatch)
        case .settings: PreferencesView(desk: desk)
        case .all: History(desk: desk, asking: $asking)
        case .inbox, .document:
            if let receipt = desk.current {
                Reader(desk: desk, item: receipt).id(receipt.id)
            } else {
                Overview(desk: desk, showBatch: $showBatch)
            }
        }
    }

    @ToolbarContentBuilder private var controls: some ToolbarContent {
        if desk.section != .overview {
            ToolbarItem(placement: .navigation) {
                Button(L("Zurück"), systemImage: "chevron.left") {
                    if desk.section == .document { desk.section = desk.documentParent } else { desk.navigate(.overview) }
                }.keyboardShortcut("[", modifiers: .command).disabled(desk.filing)
            }
        }
        if desk.section == .inbox {
            ToolbarItem { ReviewCounter(desk: desk) }
        } else if desk.section == .overview || desk.section == .all {
            if desk.section == .overview {
                ToolbarItem {
                    Button(L("Kompaktansicht"), systemImage: "pin") { openWindow(id: "compact") }
                        .help(L("Kompaktansicht über anderen Fenstern anzeigen"))
                }
            } else {
                ToolbarItem {
                    Menu(L("Importieren"), systemImage: "plus") {
                        Button(L("PDF importieren …"), systemImage: "doc.badge.plus") { desk.importPDFs() }
                            .keyboardShortcut("o")
                        Button(L("Ordner importieren …"), systemImage: "folder.badge.plus") { showBatch = true }
                    }.help(L("PDF oder Ordner importieren"))
                }
            }
            if desk.section == .overview {
                ToolbarItem {
                    Button(L("Verlauf durchsuchen"), systemImage: "magnifyingglass") { desk.navigate(.all) }
                        .keyboardShortcut("f").help(L("Verlauf durchsuchen"))
                }
            }
            ToolbarItem {
                Button(L("Einstellungen"), systemImage: "gearshape") { desk.settings(.folders) }
                    .keyboardShortcut(",").help(L("Einstellungen"))
            }
        }
    }
}

private struct ReviewCounter: View {
    let desk: Desk
    var body: some View {
        let queue = desk.matched
        if let index = queue.firstIndex(where: { $0.id == desk.selected }), queue.count > 1 {
            HStack(spacing: 8) {
                Button(L("Vorheriger Scan"), systemImage: "chevron.left") { desk.choose(queue[index - 1].id) }
                    .disabled(index == 0)
                Text(L("%lld von %lld", index + 1, queue.count)).monospacedDigit().font(.caption)
                Button(L("Nächster Scan"), systemImage: "chevron.right") { desk.choose(queue[index + 1].id) }
                    .disabled(index + 1 == queue.count)
            }.disabled(desk.filing)
        }
    }
}

private struct History: View {
    @Bindable var desk: Desk
    @Binding var asking: Bool
    @FocusState private var focused: Bool
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(L("Name, Text oder Nummer"), text: $desk.query)
                        .textFieldStyle(.plain).focused($focused)
                    if !desk.query.isEmpty {
                        Button(L("Suche löschen"), systemImage: "xmark.circle.fill") { desk.query = "" }
                            .labelStyle(.iconOnly).buttonStyle(.plain)
                    }
                }.padding(.horizontal, 12).frame(height: 34).background(.quaternary, in: Capsule())
                Button(L("Bibliothek fragen"), systemImage: "text.bubble") { asking = true }.buttonStyle(.glass)
            }.padding(.horizontal, 20).padding(.vertical, 12)
            let entries = desk.matched
            if entries.isEmpty {
                ContentUnavailableView(
                    desk.query.isEmpty ? L("Noch keine Scans") : L("Keine Treffer"), systemImage: "doc.text.magnifyingglass")
            } else {
                List(entries) { item in
                    Button {
                        desk.openReceipt(item)
                    } label: {
                        ReceiptLine(item: item, page: desk.hits.first(where: { $0.id == item.id })?.page)
                    }.buttonStyle(.plain).padding(.vertical, 5)
                }.listStyle(.inset)
            }
        }
        .task(id: desk.query) { await desk.lookup() }
        .onAppear { focused = true }
    }
}

struct ReceiptLine: View {
    let item: Receipt
    var page: Int?
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.stage == .failed ? "exclamationmark.triangle" : "doc.text")
                .font(.title3).foregroundStyle(item.isPending ? Color.orange : Color.scan)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 4) {
                    if let url = item.exported {
                        Image(systemName: "folder")
                        Text(url.deletingLastPathComponent().lastPathComponent).lineLimit(1).help(url.path)
                        Text("· " + item.filingExplanation).lineLimit(1).help(item.filingExplanation)
                    } else {
                        Text(item.setAside == true ? L("Nicht abgelegt") : L(item.stage.rawValue))
                    }
                    if let page { Text(L("· Seite %lld", page)) }
                }.font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(item.filedAt ?? item.received, format: .dateTime.day().month(.abbreviated).hour().minute())
                .font(.caption).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }.contentShape(Rectangle())
    }
}
