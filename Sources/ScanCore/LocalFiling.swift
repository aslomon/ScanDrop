import Foundation

public enum LocalFiling {
    public static func suggest(
        text: String,
        descriptions: [String: String],
        examples: [String: [String]]
    ) -> String? {
        guard descriptions.count <= 256, examples.count <= 256 else { return nil }
        let document = tokens(in: text, limit: 16_000)
        guard document.count >= 2 else { return nil }

        let ranked = descriptions.compactMap { id, description -> Candidate? in
            guard UUID(uuidString: id) != nil else { return nil }
            let terms = splitDescription(description)
            guard !terms.exclusions.contains(where: { !$0.isDisjoint(with: document) }) else { return nil }

            let descriptionScore = similarity(document, terms.inclusions)
            let exampleScore =
                (examples[id] ?? []).prefix(12)
                .map { similarity(document, tokens(in: $0, limit: 1_000)) }
                .max() ?? 0
            let score = max(descriptionScore, exampleScore)
            return score > 0 ? Candidate(id: id, score: score) : nil
        }.sorted { $0.score > $1.score }

        guard let best = ranked.first else { return nil }
        if ranked.count > 1, best.score - ranked[1].score < 0.18 { return nil }
        return best.id
    }

    private struct Candidate {
        let id: String
        let score: Double
    }

    private static func similarity(_ document: Set<String>, _ example: Set<String>) -> Double {
        let matches = document.intersection(example).count
        guard matches >= 2, Double(matches) / Double(example.count) >= 0.4 else { return 0 }
        return Double(matches) / Double(example.count + 2)
    }

    private static func splitDescription(_ description: String) -> (inclusions: Set<String>, exclusions: [Set<String>]) {
        let normalized = normalizedPrefix(description, limit: 2_000)
        let markers = [
            "nicht geeignet fur", "nicht fur", "ausgeschlossen", "ausgenommen", "ausschluss",
            "ausschliessen", "ohne", "keine", "keinen", "keiner", "keinem", "kein", "ausser",
            "except", "exclude",
        ]
        var inclusions = Set<String>()
        var exclusions = [Set<String>]()
        for clause in normalized.split(whereSeparator: { ".;\n".contains($0) }) {
            let padded = " " + clause.trimmingCharacters(in: .whitespaces) + " "
            let marker =
                markers
                .compactMap { padded.range(of: "\\b" + $0 + "\\b", options: .regularExpression) }
                .min { $0.lowerBound < $1.lowerBound }
            if let marker {
                inclusions.formUnion(tokens(in: String(padded[..<marker.lowerBound]), limit: 2_000))
                exclusions.append(tokens(in: String(padded[marker.upperBound...]), limit: 2_000))
            } else {
                inclusions.formUnion(tokens(in: padded, limit: 2_000))
            }
        }
        return (inclusions, exclusions)
    }

    private static func tokens(in text: String, limit: Int) -> Set<String> {
        Set(
            normalizedPrefix(text, limit: limit)
                .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .filter { $0.count >= 3 && $0.contains(where: \.isLetter) && !commonWords.contains($0) }
                .map(String.init))
    }

    private static func normalizedPrefix(_ text: String, limit: Int) -> String {
        String(decoding: text.utf8.prefix(limit), as: UTF8.self)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE"))
    }

    private static let commonWords: Set<Substring> = [
        "aber", "alle", "als", "and", "auf", "aus", "bei", "das", "dem", "den", "der", "des", "die",
        "dies", "diese", "document", "dokument", "dokumente", "ein", "eine", "for", "fur", "hier",
        "ihnen", "ihr", "ihre", "ist", "mit", "oder", "ordner", "sind", "the", "und", "von", "was",
        "wenn", "werden", "wie", "with", "zum", "zur",
    ]
}
