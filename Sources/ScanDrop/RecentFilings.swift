import AppKit
import ScanCore
import CoreGraphics
import SwiftUI

struct RecentFilings: View {
    let desk: Desk
    let compact: Bool
    let present: () -> Void

    var body: some View {
        let recent = desk.recent
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: compact ? 8 : 12) {
                HStack {
                    Text(L("Zuletzt abgelegt"))
                        .font(.system(size: 17, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if !compact {
                        Button(L("Verlauf")) {
                            desk.navigate(.all)
                            present()
                        }.buttonStyle(.link)
                    }
                }
                VStack(spacing: 0) {
                    ForEach(recent.prefix(compact ? 1 : 3)) { receipt in
                        if let output = receipt.exported {
                            if receipt.id != recent.first?.id {
                                Divider().padding(.leading, 68)
                            }
                            RecentFilingRow(
                                receipt: receipt, output: output, folder: folderLabel(for: output, recent: recent),
                                preview: desk.store.file(receipt.id, "searchable.pdf"), compact: compact
                            ) {
                                desk.openReceipt(receipt)
                                present()
                            }
                        }
                    }
                }
                .background(.quaternary.opacity(0.42), in: .rect(cornerRadius: 12))
            }
        }
    }

    private func folderLabel(for output: URL, recent: [Receipt]) -> String {
        let folder = output.deletingLastPathComponent().standardizedFileURL
        let paths = recent.compactMap { $0.exported?.deletingLastPathComponent() } + desk.preferences.folders.map(\.location)
        let sharedName = paths.contains {
            $0.lastPathComponent == folder.lastPathComponent && $0.standardizedFileURL.path != folder.path
        }
        let name = folder.lastPathComponent
        return sharedName || name.isEmpty ? folder.path(percentEncoded: false) : name
    }
}

private struct RecentFilingRow: View {
    let receipt: Receipt
    let output: URL
    let folder: String
    let preview: URL
    let compact: Bool
    let open: () -> Void
    @State private var outputPresent: Bool?
    @State private var checkingReveal = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: open) {
                HStack(spacing: 12) {
                    FilingThumbnail(url: preview, compact: compact, number: receipt.previewPage)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(receipt.name).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                        destination
                        if !compact { metadata }
                        if outputPresent == false {
                            Label(L("Datei nicht erreichbar"), systemImage: "exclamationmark.triangle")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, 12)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            if outputPresent == true {
                Button(action: reveal) {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.scan)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .disabled(checkingReveal)
                .accessibilityLabel(L("Im Finder zeigen"))
                .help(L("Im Finder zeigen · %@", output.path(percentEncoded: false)))
                .padding(.trailing, 8)
            } else {
                Spacer(minLength: 8)
            }
        }
        .task(id: output) {
            outputPresent = nil
            let exists = await Self.checkOutput(output)
            if !Task.isCancelled { outputPresent = exists }
        }
    }

    private var destination: some View {
        HStack(spacing: 4) {
            Image(systemName: "folder").foregroundStyle(Color.scan).accessibilityHidden(true)
            Text(folder).lineLimit(1).truncationMode(.middle)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.secondary)
        .help(output.deletingLastPathComponent().path(percentEncoded: false))
    }

    private var metadata: some View {
        HStack(spacing: 8) {
            Label(
                receipt.usedRule == true ? L("Automatisch") : L("Manuell"),
                systemImage: receipt.usedRule == true ? "wand.and.stars" : "checkmark"
            )
            if receipt.pages > 0 {
                Text(receipt.pages == 1 ? L("1 Seite") : L("%lld Seiten", receipt.pages))
            }
            Text(
                receipt.filedAt ?? receipt.received,
                format: .dateTime.day().month(.abbreviated).hour().minute().locale(AppLanguage.locale))
        }
        .font(.system(size: 11, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private func reveal() {
        checkingReveal = true
        Task {
            let exists = await Self.checkOutput(output)
            outputPresent = exists
            checkingReveal = false
            if exists { NSWorkspace.shared.activateFileViewerSelecting([output]) }
        }
    }

    private static func checkOutput(_ location: URL) async -> Bool {
        await Task.detached(priority: .utility) {
            var isDirectory = ObjCBool(false)
            return FileManager.default.fileExists(atPath: location.path, isDirectory: &isDirectory)
                && !isDirectory.boolValue
        }.value
    }
}

private struct FilingThumbnail: View {
    let url: URL
    let compact: Bool
    let number: Int
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(Color.scan.opacity(0.08))
            if let image {
                Image(decorative: image, scale: 2)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: 2))
                    .shadow(color: .black.opacity(0.1), radius: 8, y: 3)
                    .padding(4)
            } else {
                Image(systemName: "doc.text")
                    .foregroundStyle(Color.scan)
            }
        }
        .frame(width: compact ? 36 : 44, height: compact ? 44 : 52)
        .accessibilityHidden(true)
        .task(id: url) {
            image = nil
            let source = url
            let pageNumber = number
            let preview = await Task.detached(priority: .utility) { Self.renderPage(source, number: pageNumber) }.value
            if !Task.isCancelled { image = preview }
        }
    }

    private nonisolated static func renderPage(_ url: URL, number: Int) -> CGImage? {
        guard let document = CGPDFDocument(url as CFURL), let page = document.page(at: number) else { return nil }
        let crop = page.getBoxRect(.cropBox).intersection(page.getBoxRect(.mediaBox))
        let turned = !page.rotationAngle.isMultiple(of: 180)
        let pageWidth = turned ? crop.height : crop.width
        let pageHeight = turned ? crop.width : crop.height
        guard pageWidth.isFinite, pageHeight.isFinite, pageWidth >= 1, pageHeight >= 1 else { return nil }

        let scale = min(80 / pageWidth, 96 / pageHeight)
        let width = max(1, Int((pageWidth * scale).rounded(.down)))
        let height = max(1, Int((pageHeight * scale).rounded(.down)))
        let canvas = CGRect(x: 0, y: 0, width: width, height: height)
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(canvas)
        context.clip(to: canvas)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: canvas, rotate: 0, preserveAspectRatio: false))
        withExtendedLifetime(document) { context.drawPDFPage(page) }
        return context.makeImage()
    }
}
