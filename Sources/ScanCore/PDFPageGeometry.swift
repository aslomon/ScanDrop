import CoreGraphics
import CoreText
import Foundation

struct PDFPageGeometry {
    let source: CGPDFPage
    let index: Int
    let bounds: CGRect

    init(page: CGPDFPage, index: Int) throws {
        let media = page.getBoxRect(.mediaBox)
        let crop = page.getBoxRect(.cropBox)
        let rotation = page.rotationAngle
        guard Self.validBox(media), Self.validBox(crop), rotation.isMultiple(of: 90) else {
            throw PDFEngineError.invalidPage(index)
        }
        let visible = crop.intersection(media)
        guard !visible.isNull, Self.validBox(visible) else {
            throw PDFEngineError.invalidPage(index)
        }
        let turned = !rotation.isMultiple(of: 180)
        source = page
        self.index = index
        bounds = CGRect(
            x: 0, y: 0, width: turned ? visible.height : visible.width,
            height: turned ? visible.width : visible.height)
    }

    func raster(mode: ScanMode) throws -> CGImage {
        let (dpi, edgeLimit, pixelLimit): (CGFloat, CGFloat, CGFloat) =
            mode == .finePrint
            ? (600, 6_144, 24_000_000) : (300, 4_096, 12_000_000)
        let scale = min(
            dpi / 72, edgeLimit / max(bounds.width, bounds.height),
            (pixelLimit / (bounds.width * bounds.height)).squareRoot())
        let width = max(1, Int((bounds.width * scale).rounded(.down)))
        let height = max(1, Int((bounds.height * scale).rounded(.down)))
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else {
            throw PDFEngineError.rasterUnavailable(index)
        }
        let canvas = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(canvas)
        drawOriginal(in: context, canvas: canvas)
        guard let image = context.makeImage() else { throw PDFEngineError.rasterUnavailable(index) }
        return image
    }

    func write(to context: CGContext, recognizedLines: [PDFRecognizedLine]) {
        var mediaBox = bounds
        let boxData = Data(bytes: &mediaBox, count: MemoryLayout<CGRect>.size)
        context.beginPDFPage([kCGPDFContextMediaBox: boxData] as CFDictionary)
        drawOriginal(in: context, canvas: bounds)
        for line in recognizedLines {
            drawText(line, in: context)
        }
        context.endPDFPage()
    }

    private func drawOriginal(in context: CGContext, canvas: CGRect) {
        context.saveGState()
        context.clip(to: canvas)
        // Quartz can center a page without enlarging it. Scale the OCR raster explicitly.
        context.scaleBy(x: canvas.width / bounds.width, y: canvas.height / bounds.height)
        context.concatenate(
            source.getDrawingTransform(
                .cropBox, rect: bounds, rotate: 0,
                preserveAspectRatio: false))
        context.drawPDFPage(source)
        context.restoreGState()
    }

    private func drawText(_ recognized: PDFRecognizedLine, in context: CGContext) {
        let bottomLeft = denormalize(recognized.bottomLeft)
        let bottomRight = denormalize(recognized.bottomRight)
        let topLeft = denormalize(recognized.topLeft)
        let width = hypot(bottomRight.x - bottomLeft.x, bottomRight.y - bottomLeft.y)
        let height = hypot(topLeft.x - bottomLeft.x, topLeft.y - bottomLeft.y)
        guard width > 0, height > 0 else { return }

        let font = CTFontCreateWithName("Helvetica" as CFString, 12, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font
        ]
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(
                string: recognized.text,
                attributes: attributes))
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let lineWidth = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        guard lineWidth > 0, ascent + descent > 0 else { return }
        context.saveGState()
        context.translateBy(x: bottomLeft.x, y: bottomLeft.y)
        context.rotate(by: atan2(bottomRight.y - bottomLeft.y, bottomRight.x - bottomLeft.x))
        context.scaleBy(x: width / lineWidth, y: height / (ascent + descent))
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: 0, y: descent)
        context.setTextDrawingMode(.invisible)
        CTLineDraw(line, context)
        context.restoreGState()
    }

    private func denormalize(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * bounds.width, y: point.y * bounds.height)
    }

    private static func validBox(_ box: CGRect) -> Bool {
        box.origin.x.isFinite && box.origin.y.isFinite && abs(box.origin.x) <= 1_440_000 && abs(box.origin.y) <= 1_440_000
            && box.width.isFinite && box.height.isFinite && (1...14_400).contains(box.width) && (1...14_400).contains(box.height)
    }
}
