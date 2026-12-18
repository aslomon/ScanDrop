import Foundation
import PDFKit

enum PDFDerivativeOrder {
    static func write(_ source: URL, sourceIndices: [Int], to destination: URL) throws {
        guard let document = PDFDocument(url: source) else { throw PDFEngineError.derivativeUnavailable }
        let indices = Array(0..<document.pageCount)
        guard sourceIndices.sorted() == indices else { throw PDFEngineError.derivativeUnavailable }
        var currentOrder = indices
        var positionOfSource = indices

        // Swap native PDF pages and keep both directions of the permutation in sync.
        for (destinationIndex, sourceIndex) in sourceIndices.enumerated() {
            try Task.checkCancellation()
            let currentPosition = positionOfSource[sourceIndex]
            if currentPosition == destinationIndex { continue }
            positionOfSource[currentOrder[destinationIndex]] = currentPosition
            positionOfSource[sourceIndex] = destinationIndex
            currentOrder.swapAt(destinationIndex, currentPosition)
            document.exchangePage(at: destinationIndex, withPageAt: currentPosition)
        }

        guard document.write(to: destination) else { throw PDFEngineError.derivativeUnavailable }
        try verify(destination, against: source, sourceIndices: sourceIndices)
    }

    private static func verify(_ destination: URL, against source: URL, sourceIndices: [Int]) throws {
        guard let original = PDFDocument(url: source), let reordered = PDFDocument(url: destination),
            original.pageCount == sourceIndices.count, reordered.pageCount == sourceIndices.count
        else { throw PDFEngineError.derivativeUnavailable }
        for (index, sourceIndex) in sourceIndices.enumerated() {
            try Task.checkCancellation()
            try autoreleasepool {
                guard let original = original.page(at: sourceIndex), original.pageRef != nil,
                    let page = reordered.page(at: index), page.pageRef != nil,
                    page.bounds(for: .mediaBox) == original.bounds(for: .mediaBox),
                    page.bounds(for: .cropBox) == original.bounds(for: .cropBox),
                    page.rotation == original.rotation
                else { throw PDFEngineError.invalidPage(index + 1) }
                guard page.string == original.string else { throw PDFEngineError.missingText(index + 1) }
            }
        }
    }
}
