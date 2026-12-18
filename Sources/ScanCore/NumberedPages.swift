import Foundation

enum NumberedPages {
    private struct MarkerStyle: Equatable {
        let label: Substring
        let separator: Substring
    }

    private struct Marker {
        let number: Int
        let total: Int
        let style: MarkerStyle
    }

    static func sourceIndices(for pages: [String]) -> [Int]? {
        guard (1...1_000).contains(pages.count) else { return nil }
        var sourceIndices = [Int?](repeating: nil, count: pages.count)
        var style: MarkerStyle?

        for (sourceIndex, page) in pages.enumerated() {
            guard let marker = uniqueMarker(in: page),
                marker.total == pages.count,
                (1...pages.count).contains(marker.number),
                sourceIndices[marker.number - 1] == nil,
                style == nil || style == marker.style
            else { return nil }
            style = marker.style
            sourceIndices[marker.number - 1] = sourceIndex
        }

        return sourceIndices.compactMap { $0 }
    }

    private static func uniqueMarker(in page: String) -> Marker? {
        let lines = page.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var marker: Marker?

        for (index, line) in lines.enumerated() {
            guard let candidate = parseMarker(line) else { continue }
            guard marker == nil, index < 4 || index >= lines.count - 4 else { return nil }
            marker = candidate
        }

        return marker
    }

    private static func parseMarker(_ line: String) -> Marker? {
        guard line.utf8.count <= 48,
            let match = line.lowercased().wholeMatch(
                of:
                    #/
                    (seite|page)[\p{Zs}\t]+([0-9]{1,4})
                    (?:[\p{Zs}\t]+(von|of)[\p{Zs}\t]+|[\p{Zs}\t]*(/)[\p{Zs}\t]*)
                    ([0-9]{1,4})
                    /#
            ),
            let separator = match.3 ?? match.4,
            separator == "/" || (match.1 == "seite" && separator == "von") || (match.1 == "page" && separator == "of"),
            let number = Int(match.2),
            let total = Int(match.5)
        else { return nil }

        return Marker(number: number, total: total, style: MarkerStyle(label: match.1, separator: separator))
    }
}
