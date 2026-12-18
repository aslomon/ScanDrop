import CoreGraphics
import Darwin
import Foundation
import PDFKit

public enum ScanMode: String, Codable, Sendable, CaseIterable {
    case documents
    case finePrint
    case numbered
}

public struct ProcessedScan: Sendable {
    public let pages: [String]
    /// One-based original page number for each page in the searchable derivative.
    public let sourcePages: [Int]
    public let embeddedPageCount: Int
    public let orderUnclear: Bool
}

public enum PDFEngine {
    private static let maximumFileBytes = 1_073_741_824
    private static let maximumPages = 1_000
    private static let maximumPageTextBytes = 1_048_576
    private static let maximumDocumentTextBytes = 32 * 1_048_576

    public static func process(source: URL, destination: URL) throws -> [String] {
        try process(source: source, destination: destination, mode: .documents).pages
    }

    public static func process(source: URL, destination: URL, mode: ScanMode) throws -> ProcessedScan {
        let input = try openSource(source)
        let parent = destination.deletingLastPathComponent()
        let staging = parent.appending(path: ".scandrop-pdf-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: staging, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: staging) }

        let working = staging.appending(path: "derivative.pdf")
        let (texts, embeddedPageCount) = try writeDerivative(input, to: working, mode: mode)
        try verifyDerivative(working, expectedTexts: texts)
        let checksOrder = mode == .numbered && texts.count > 1
        let inferredOrder = checksOrder ? NumberedPages.sourceIndices(for: texts) : nil
        let identity = Array(texts.indices)
        let indices = inferredOrder ?? identity
        let ready: URL
        if indices != identity {
            ready = staging.appending(path: "reordered.pdf")
            try PDFDerivativeOrder.write(working, sourceIndices: indices, to: ready)
        } else {
            ready = working
        }
        try publish(ready, to: destination)
        return ProcessedScan(
            pages: indices.map { texts[$0] },
            sourcePages: indices.map { $0 + 1 },
            embeddedPageCount: embeddedPageCount,
            orderUnclear: checksOrder && inferredOrder == nil)
    }

    private static func publish(_ working: URL, to destination: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: working.path)
        let file = try FileHandle(forWritingTo: working)
        defer { try? file.close() }
        try file.synchronize()
        try Task.checkCancellation()
        // A same-volume hard link publishes the verified result without replacing any name.
        guard link(working.path, destination.path) == 0 else {
            let code = errno
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
        }
    }

    private static func openSource(_ source: URL) throws -> PDFDocument {
        let attributes = try source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard attributes.isRegularFile == true, let size = attributes.fileSize,
            size > 0, size <= maximumFileBytes
        else {
            throw PDFEngineError.invalidDocument
        }
        try validateEnvelope(source, byteCount: size)
        guard let input = PDFDocument(url: source) else {
            throw PDFEngineError.invalidDocument
        }
        guard !input.isEncrypted, !input.isLocked else { throw PDFEngineError.encryptedDocument }
        guard input.pageCount > 0, input.pageCount <= maximumPages else { throw PDFEngineError.pageLimit }
        return input
    }

    private static func validateEnvelope(_ url: URL, byteCount: Int) throws {
        let reader = try FileHandle(forReadingFrom: url)
        defer { try? reader.close() }
        let headerSize = min(byteCount, 1_024)
        let tailSize = min(byteCount, 4_096)
        guard let header = try reader.read(upToCount: headerSize),
            header.range(of: Data("%PDF-".utf8)) != nil
        else {
            throw PDFEngineError.invalidDocument
        }
        try reader.seek(toOffset: UInt64(byteCount - tailSize))
        guard let tail = try reader.read(upToCount: tailSize),
            let end = tail.range(of: Data("%%EOF".utf8), options: .backwards),
            tail[end.upperBound...].allSatisfy({ [0, 9, 10, 12, 13, 32].contains($0) })
        else {
            throw PDFEngineError.invalidDocument
        }
    }

    private static func writeDerivative(_ input: PDFDocument, to working: URL, mode: ScanMode) throws
        -> (texts: [String], embeddedPageCount: Int)
    {
        guard let output = CGContext(working as CFURL, mediaBox: nil, nil) else {
            throw PDFEngineError.derivativeUnavailable
        }
        defer { output.closePDF() }
        var texts: [String] = []
        var totalTextBytes = 0
        var embeddedPageCount = 0

        for index in 0..<input.pageCount {
            try Task.checkCancellation()
            let (text, isEmbedded) = try autoreleasepool {
                guard let original = input.page(at: index), let page = original.pageRef else {
                    throw PDFEngineError.invalidPage(index + 1)
                }
                let geometry = try PDFPageGeometry(page: page, index: index + 1)
                let embedded = original.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let lines = embedded.isEmpty ? try PDFPageOCR.recognize(geometry, mode: mode) : []
                geometry.write(to: output, recognizedLines: lines)
                return (embedded.isEmpty ? lines.map(\.text).joined(separator: "\n") : embedded, !embedded.isEmpty)
            }
            let byteCount = text.utf8.count
            totalTextBytes += byteCount
            guard byteCount <= maximumPageTextBytes, totalTextBytes <= maximumDocumentTextBytes else {
                throw PDFEngineError.textLimit
            }
            texts.append(text)
            if isEmbedded { embeddedPageCount += 1 }
        }
        return (texts, embeddedPageCount)
    }

    private static func verifyDerivative(_ url: URL, expectedTexts: [String]) throws {
        guard let document = PDFDocument(url: url), document.pageCount == expectedTexts.count else {
            throw PDFEngineError.derivativeUnavailable
        }
        for (index, expected) in expectedTexts.enumerated() {
            try Task.checkCancellation()
            try autoreleasepool {
                guard let page = document.page(at: index), page.pageRef != nil else {
                    throw PDFEngineError.invalidPage(index + 1)
                }
                if !expected.isEmpty,
                    (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                {
                    throw PDFEngineError.missingText(index + 1)
                }
            }
        }
    }
}

enum PDFEngineError: LocalizedError {
    case invalidDocument
    case encryptedDocument
    case pageLimit
    case invalidPage(Int)
    case textLimit
    case rasterUnavailable(Int)
    case derivativeUnavailable
    case missingText(Int)

    var errorDescription: String? {
        switch self {
        case .invalidDocument: L("Die Eingabedatei ist kein lesbares PDF innerhalb der erlaubten Größe.")
        case .encryptedDocument: L("Verschlüsselte PDFs müssen geprüft werden.")
        case .pageLimit: L("Die Seitenzahl der PDF liegt außerhalb des unterstützten Bereichs.")
        case .invalidPage(let page): L("Seite %lld ist nicht lesbar oder überschreitet die unterstützten Abmessungen.", page)
        case .textLimit: L("Der Dokumenttext überschreitet die erlaubte Größe.")
        case .rasterUnavailable(let page): L("Seite %lld konnte für die Texterkennung nicht dargestellt werden.", page)
        case .derivativeUnavailable: L("Die durchsuchbare PDF konnte nicht geschrieben oder geprüft werden.")
        case .missingText(let page): L("Der durchsuchbare Text auf Seite %lld konnte nicht geprüft werden.", page)
        }
    }
}
