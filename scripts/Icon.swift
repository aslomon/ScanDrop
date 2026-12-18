import AppKit

func drawIcon(_ context: CGContext) {
    func block(
        _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
        _ radius: CGFloat, _ color: NSColor
    ) {
        let rect = CGRect(x: x, y: y, width: width, height: height)
        context.setFillColor(color.cgColor)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
    }
    let mint = NSColor(srgbRed: 0.35, green: 0.85, blue: 0.75, alpha: 1)
    let teal = NSColor(srgbRed: 0.03, green: 0.48, blue: 0.45, alpha: 1)
    block(98, 98, 828, 828, 190, teal)
    context.saveGState()
    context.translateBy(x: 512, y: 512)
    context.rotate(by: 0.17)
    block(-236, -246, 428, 524, 52, mint)
    context.restoreGState()
    context.setShadow(offset: CGSize(width: 0, height: -8), blur: 20, color: NSColor.black.withAlphaComponent(0.18).cgColor)
    block(300, 240, 430, 538, 52, .white)
    context.setShadow(offset: .zero, blur: 0, color: nil)
    for (index, width) in [170, 286, 246, 284, 196].enumerated() {
        block(370, 666 - CGFloat(index * 78), CGFloat(width), 28, 14, teal.withAlphaComponent(0.62))
    }
    block(184, 461, 656, 48, 24, teal)
    block(184, 478, 656, 35, 17, mint)
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext
        else { exit(1) }
        let ratio = CGFloat(pixels) / 1024
        context.scaleBy(x: ratio, y: ratio)
        drawIcon(context)
        let suffix = scale == 1 ? "" : "@2x"
        guard let png = bitmap.representation(using: .png, properties: [:]) else { exit(1) }
        try png.write(to: directory.appending(path: "icon_\(points)x\(points)\(suffix).png"))
    }
}
