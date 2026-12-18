import Foundation

struct SearchQuery {
    let literal: String
    let terms: [String]

    init(_ raw: String) {
        literal = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = literal.split { character in
            !character.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
        }
        var seen = Set<String>()
        terms = Array(words.map(String.init).filter { seen.insert($0.lowercased()).inserted }.prefix(16))
    }

    var match: String { terms.map { "\"\($0.replacingOccurrences(of: "\"", with: "\"\""))\"" }.joined(separator: " OR ") }
}

struct SearchVector {
    private let values: [Float]

    init?(_ values: [Float]) {
        guard (1...4_096).contains(values.count), values.allSatisfy(\.isFinite) else { return nil }
        let length = values.reduce(0.0) { $0 + Double($1) * Double($1) }.squareRoot()
        guard length > 0 else { return nil }
        self.values = values.map { Float(Double($0) / length) }
    }

    var data: Data { values.withUnsafeBytes { Data($0) } }

    func similarity(to data: Data) -> Float? {
        let width = MemoryLayout<Float>.size
        guard data.count == values.count * width else { return nil }
        return data.withUnsafeBytes { bytes in
            values.enumerated().reduce(0) { score, entry in
                score + entry.element * bytes.loadUnaligned(fromByteOffset: entry.offset * width, as: Float.self)
            }
        }
    }
}

struct LexicalCandidate {
    let hit: SearchHit
    let exact: Bool
}

struct SearchIdentifier {
    private static let separators: Set<Character> = ["-", "‐", "‑", "–", "—", "/", "_", "."]

    static func canonical(_ token: String) -> String? {
        guard token.utf8.count <= 80,
            token.contains(where: isDigit),
            token.allSatisfy({ isBase($0) || separators.contains($0) })
        else { return nil }
        return String(token.filter(isBase)).lowercased()
    }

    static func indexText(title: String, body: String) -> String {
        let tokens = (title + "\n" + body).split { !isBase($0) && !separators.contains($0) }
        return Set(tokens.compactMap { canonical(String($0)) }).sorted().joined(separator: " ")
    }

    private static func isDigit(_ character: Character) -> Bool {
        character.unicodeScalars.count == 1 && character.unicodeScalars.allSatisfy(CharacterSet.decimalDigits.contains)
    }

    private static func isBase(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy(CharacterSet.alphanumerics.contains)
    }
}

private struct SearchPageKey: Hashable {
    let id: String
    let page: Int
    init(_ hit: SearchHit) { id = hit.id; page = hit.page }
}

struct SearchRanking {
    let database: SearchDatabase
    let scope: String?
    private static let candidateLimit = 80

    private var scopeClause: String {
        scope == nil ? "1" : "doc_id IN (SELECT value FROM json_each(?))"
    }

    func lexical(_ query: SearchQuery) throws -> [LexicalCandidate] {
        let terms = try termMatches(query)
        guard let identifier = SearchIdentifier.canonical(query.literal) else { return terms }
        let preferred = try identifierMatches(identifier)
        let passages = Dictionary(uniqueKeysWithValues: terms.map { (SearchPageKey($0.hit), $0.hit) })
        let exactKeys = Set(preferred.map(SearchPageKey.init))
        let exact = preferred.map { LexicalCandidate(hit: passages[SearchPageKey($0)] ?? $0, exact: true) }
        let remaining = terms.filter { !exactKeys.contains(SearchPageKey($0.hit)) }
        return Array((exact + remaining).prefix(Self.candidateLimit))
    }

    private func identifierMatches(_ identifier: String) throws -> [SearchHit] {
        let statement = try database.statement(
            """
            SELECT display_id, title, page, substr(body, 1, 600)
            FROM pages JOIN page_identifiers ON pages.rowid = page_identifiers.rowid
                JOIN page_text ON pages.rowid = page_text.rowid
            WHERE \(scopeClause) AND page_identifiers MATCH ?
            ORDER BY doc_id, page
            LIMIT ?
            """)
        var bindings: [SearchBinding] = scope.map { [.text($0)] } ?? []
        bindings.append(contentsOf: [.text("\"\(identifier)\""), .integer(Int64(Self.candidateLimit))])
        try statement.bind(bindings)
        var hits: [SearchHit] = []
        while try statement.next() { hits.append(SearchIndex.hit(from: statement)) }
        return hits
    }

    private func termMatches(_ query: SearchQuery) throws -> [LexicalCandidate] {
        let terms = try JSONEncoder().encode(query.terms)
        let statement = try database.statement(
            """
            WITH query_terms AS (SELECT value AS term FROM json_each(?))
            SELECT display_id, title, page, substr(snippet(page_text, 1, '', '', ' … ', 32), 1, 1200),
                instr(lower(body), lower(?)) > 0 OR instr(lower(title), lower(?)) > 0 AS exact
            FROM pages JOIN page_text ON pages.rowid = page_text.rowid
            WHERE \(scopeClause) AND page_text MATCH ?
            ORDER BY exact DESC, (
                SELECT count(*) FROM query_terms
                WHERE instr(lower(body), lower(term)) > 0 OR instr(lower(title), lower(term)) > 0
            ) DESC, doc_id, page
            LIMIT ?
            """)
        var bindings: [SearchBinding] = [
            .text(String(decoding: terms, as: UTF8.self)), .text(query.literal), .text(query.literal),
        ]
        if let scope { bindings.append(.text(scope)) }
        bindings.append(contentsOf: [.text(query.match), .integer(Int64(Self.candidateLimit))])
        try statement.bind(bindings)
        var candidates: [LexicalCandidate] = []
        while try statement.next() {
            candidates.append(LexicalCandidate(hit: SearchIndex.hit(from: statement), exact: statement.integer(4) == 1))
        }
        return candidates
    }

    func semantic(_ vector: SearchVector, model: String?) throws -> [SearchHit] {
        let statement = try database.statement(
            """
            SELECT display_id, title, page, substr(body, 1, 600), vector
            FROM pages JOIN page_text ON pages.rowid = page_text.rowid
            WHERE \(scopeClause) AND vector IS NOT NULL
                AND (? IS NULL OR doc_id IN (SELECT doc_id FROM vector_models WHERE model = ?))
            ORDER BY doc_id, page
            """)
        var bindings: [SearchBinding] = scope.map { [.text($0)] } ?? []
        let modelBinding: SearchBinding = model.map(SearchBinding.text) ?? .blob(nil)
        bindings.append(contentsOf: [modelBinding, modelBinding])
        try statement.bind(bindings)
        var best: [(score: Float, hit: SearchHit)] = []
        while try statement.next() {
            guard let data = statement.blob(4), let score = vector.similarity(to: data), score >= 0.25 else {
                continue
            }
            let position = best.firstIndex { $0.score < score } ?? best.endIndex
            if position < Self.candidateLimit {
                best.insert((score, SearchIndex.hit(from: statement)), at: position)
                if best.count > Self.candidateLimit { best.removeLast() }
            }
        }
        return best.map(\.hit)
    }

    func combine(_ lexical: [LexicalCandidate], _ semantic: [SearchHit], limit: Int) -> [SearchHit] {
        var scores: [SearchPageKey: (hit: SearchHit, score: Double)] = [:]
        for (rank, item) in lexical.enumerated() {
            scores[SearchPageKey(item.hit)] = (item.hit, (item.exact ? 1 : 0) + 2.0 / Double(rank + 60))
        }
        for (rank, hit) in semantic.enumerated() {
            let key = SearchPageKey(hit)
            let previous = scores[key] ?? (hit, 0)
            scores[key] = (previous.hit, previous.score + 1.0 / Double(rank + 60))
        }
        return scores.values.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            if $0.hit.id != $1.hit.id { return $0.hit.id < $1.hit.id }
            return $0.hit.page < $1.hit.page
        }.prefix(limit).map(\.hit)
    }
}
