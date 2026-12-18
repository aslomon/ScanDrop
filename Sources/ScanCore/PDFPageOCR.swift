import CoreGraphics
import ImageIO
import Vision

struct PDFRecognizedLine {
    let text: String
    let bottomLeft: CGPoint
    let bottomRight: CGPoint
    let topLeft: CGPoint
    let confidence: Float

    var weightedLength: Float { Float(text.count) * confidence }
}

enum PDFPageOCR {
    static func recognize(_ geometry: PDFPageGeometry, mode: ScanMode) throws -> [PDFRecognizedLine] {
        let image = try geometry.raster(mode: mode)
        let languages = preferredLanguages
        var best = try recognize(image, orientation: .up, languages: languages)
        if score(best) >= 12 { return best }
        for orientation: CGImagePropertyOrientation in [.down, .left, .right] {
            try Task.checkCancellation()
            let alternative = try recognize(image, orientation: orientation, languages: languages)
            if score(alternative) > score(best) { best = alternative }
        }
        return best
    }

    private static var preferredLanguages: [String] {
        switch AppLanguage.current {
        // Vision permits only English alongside Chinese in the explicit language list.
        case .chinese: ["zh-Hans", "en-US"]
        case .french: ["fr-FR", "en-US", "de-DE"]
        case .english: ["en-US", "de-DE", "fr-FR"]
        case .german, .system: ["de-DE", "en-US", "fr-FR"]
        }
    }

    private static func recognize(
        _ image: CGImage, orientation: CGImagePropertyOrientation, languages: [String]
    ) throws -> [PDFRecognizedLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        if let supported = try? request.supportedRecognitionLanguages() {
            let preferred = languages.filter(supported.contains)
            if !preferred.isEmpty { request.recognitionLanguages = preferred }
        }
        // Preserve identifiers instead of asking the language model to repair spelling.
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first, !candidate.string.isEmpty else { return nil }
            let bottomLeft = originalPoint(observation.bottomLeft, orientation: orientation)
            let bottomRight = originalPoint(observation.bottomRight, orientation: orientation)
            let topLeft = originalPoint(observation.topLeft, orientation: orientation)
            guard [bottomLeft, bottomRight, topLeft].allSatisfy(isOnPage) else { return nil }
            return PDFRecognizedLine(
                text: candidate.string, bottomLeft: bottomLeft, bottomRight: bottomRight,
                topLeft: topLeft, confidence: candidate.confidence)
        }
    }

    private static func score(_ lines: [PDFRecognizedLine]) -> Float {
        lines.reduce(0) { $0 + $1.weightedLength }
    }

    private static func originalPoint(_ point: CGPoint, orientation: CGImagePropertyOrientation) -> CGPoint {
        switch orientation {
        case .down: CGPoint(x: 1 - point.x, y: 1 - point.y)
        case .left: CGPoint(x: point.y, y: 1 - point.x)
        case .right: CGPoint(x: 1 - point.y, y: point.x)
        default: point
        }
    }

    private static func isOnPage(_ point: CGPoint) -> Bool {
        (0...1).contains(point.x) && (0...1).contains(point.y)
    }
}
