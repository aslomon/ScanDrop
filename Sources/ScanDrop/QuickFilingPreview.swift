import PDFKit
import ScanCore

import SwiftUI

struct QuickFilingPreview: View {
    let url: URL
    let page: Int
    let zoomed: Bool
    @State private var image: CGImage?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let image {
                    GeometryReader { proxy in
                        Image(decorative: image, scale: 2).resizable()
                            .aspectRatio(contentMode: zoomed ? .fill : .fit)
                            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                            .clipped()
                    }
                    .clipShape(.rect(cornerRadius: 4))
                    .shadow(color: .black.opacity(0.1), radius: 8, y: 3)
                    .padding(12)
                } else {
                    Image(systemName: "doc.text").font(.system(size: 28, weight: .light))
                        .foregroundStyle(Color.scan)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if image != nil {
                Text(L("Seite %lld", page))
                    .font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.regularMaterial, in: .capsule)
                    .padding(8)
            }
        }
        .task(id: page) {
            image = nil
            let source = url
            let number = page
            let thumbnail = await Task.detached(priority: .utility) { Self.render(source, number: number) }.value
            if !Task.isCancelled { image = thumbnail }
        }
    }

    private nonisolated static func render(_ url: URL, number: Int) -> CGImage? {
        guard number > 0, let document = PDFDocument(url: url), let page = document.page(at: number - 1) else {
            return nil
        }
        let thumbnail = page.thumbnail(of: CGSize(width: 860, height: 1280), for: .cropBox)
        var rect = CGRect(origin: .zero, size: thumbnail.size)
        return thumbnail.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }
}
