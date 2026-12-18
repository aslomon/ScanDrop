import Foundation

enum ConditionalPassage {
    // A small model can invert a condition despite citing a real page.
    // Prefer a contiguous excerpt with surrounding lines to a generated interpretation.
    private static let markers: Set<String> = [
        "wenn", "falls", "sofern", "sollte", "sollten", "bereits", "andernfalls", "sonst", "vorausgesetzt",
        "unless", "if", "otherwise", "already", "provided", "except",
    ]

    private static func hasCondition(_ text: String) -> Bool {
        text.lowercased().split(whereSeparator: { !$0.isLetter }).contains { markers.contains(String($0)) }
    }

    static func extract(from source: String, summary: String) -> String? {
        let lines = source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let condition = lines.firstIndex { hasCondition(String($0)) }
        guard condition != nil || hasCondition(summary) else { return nil }
        guard let index = condition else { return String(source.prefix(900)) }
        var range = index..<(index + 1)
        var length = lines[index].count
        for offset in [1, -1, -2, -3, -4, -5, 2] {
            let neighbor = index + offset
            guard lines.indices.contains(neighbor), neighbor == range.lowerBound - 1 || neighbor == range.upperBound,
                length + lines[neighbor].count + 1 <= 900
            else { continue }
            range = min(neighbor, range.lowerBound)..<max(range.upperBound, neighbor + 1)
            length += lines[neighbor].count + 1
        }
        return String(lines[range].joined(separator: "\n").prefix(900))
    }
}
