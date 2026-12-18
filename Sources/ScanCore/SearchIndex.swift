import Foundation

public struct SearchHit: Codable, Sendable {
    public let id: String
    public let title: String
    public let page: Int
    public let excerpt: String
}

public struct SearchIndex: Sendable {
    private static let filename = "search-v1.sqlite3"
    private let url: URL
    private let readOnly: Bool

    public init(directory: URL) throws {
        url = directory.appendingPathComponent(Self.filename)
        readOnly = false
        let database = try open()
        try database.transaction {
            try database.execute(
                """
                CREATE TABLE IF NOT EXISTS pages (
                    doc_id TEXT NOT NULL, display_id TEXT NOT NULL,
                    page INTEGER NOT NULL, vector BLOB, UNIQUE(doc_id, page)
                );
                CREATE TABLE IF NOT EXISTS vector_models (doc_id TEXT PRIMARY KEY, model TEXT NOT NULL);
                CREATE VIRTUAL TABLE IF NOT EXISTS page_text USING fts5(
                    title, body, tokenize='unicode61 remove_diacritics 2'
                );
                CREATE VIRTUAL TABLE IF NOT EXISTS page_identifiers USING fts5(identifiers);
                INSERT INTO page_text(page_text, rank) VALUES('secure-delete', 1);
                INSERT INTO page_identifiers(page_identifiers, rank) VALUES('secure-delete', 1);
                """)
            try Self.backfillIdentifiers(in: database)
        }
    }

    public init(readOnlyDirectory: URL) {
        url = readOnlyDirectory.appendingPathComponent(Self.filename)
        readOnly = true
    }

    public func replace(
        id: String, title: String, pages: [String], vectors: [[Float]],
        vectorModel: String? = nil
    ) throws {
        guard let documentID = UUID(uuidString: id), pages.count <= 1_000 else {
            throw SearchIndexError.invalidDocument
        }
        guard vectors.isEmpty || vectors.count == pages.count else {
            throw SearchIndexError.invalidVectors
        }
        let database = try openWriter()
        try database.transaction {
            try delete(documentID, from: database)
            if let vectorModel, !vectors.isEmpty {
                try database.statement("INSERT INTO vector_models(doc_id, model) VALUES (?, ?)")
                    .write([.text(documentID.uuidString), .text(vectorModel)])
            }
            let metadata = try database.statement(
                "INSERT INTO pages(doc_id, display_id, page, vector) VALUES (?, ?, ?, ?)"
            )
            let content = try database.statement("INSERT INTO page_text(rowid, title, body) VALUES (?, ?, ?)")
            let identifiers = try database.statement("INSERT INTO page_identifiers(rowid, identifiers) VALUES (?, ?)")
            for (offset, page) in pages.enumerated() {
                let embedding = vectors.isEmpty ? nil : SearchVector(vectors[offset])
                try metadata.write([
                    .text(documentID.uuidString), .text(id), .integer(Int64(offset + 1)), .blob(embedding?.data),
                ])
                let rowID = SearchBinding.integer(database.lastRowID)
                try content.write([rowID, .text(title), .text(page)])
                try identifiers.write([rowID, .text(SearchIdentifier.indexText(title: title, body: page))])
            }
        }
    }

    public func rename(id: String, title: String) throws {
        guard let documentID = UUID(uuidString: id) else { throw SearchIndexError.invalidDocument }
        let database = try openWriter()
        try database.transaction {
            let binding = SearchBinding.text(documentID.uuidString)
            try database.statement(
                """
                UPDATE page_text SET title = ?
                WHERE rowid IN (SELECT rowid FROM pages WHERE doc_id = ?)
                """
            ).write([.text(title), binding])

            let pages = try database.statement(
                """
                SELECT pages.rowid, body
                FROM pages JOIN page_text ON pages.rowid = page_text.rowid
                WHERE doc_id = ?
                """)
            try pages.bind([binding])
            let identifiers = try database.statement(
                "INSERT OR REPLACE INTO page_identifiers(rowid, identifiers) VALUES (?, ?)"
            )
            while try pages.next() {
                try identifiers.write([
                    .integer(Int64(pages.integer(0))),
                    .text(SearchIdentifier.indexText(title: title, body: pages.text(1))),
                ])
            }
        }
    }

    public func remove(id: String) throws {
        guard let documentID = UUID(uuidString: id) else { throw SearchIndexError.invalidDocument }
        let database = try openWriter()
        try database.transaction { try delete(documentID, from: database) }
    }

    public func search(_ query: String, vector: [Float]?, limit: Int, vectorModel: String? = nil) throws -> [SearchHit] {
        try rankedSearch(query, vector: vector, limit: limit, scope: nil, vectorModel: vectorModel)
    }

    public func search(
        _ query: String, vector: [Float]?, limit: Int, allowedDocumentIDs: Set<UUID>
    ) throws -> [SearchHit] {
        guard !allowedDocumentIDs.isEmpty else { return [] }
        let scope = try JSONEncoder().encode(allowedDocumentIDs.map(\.uuidString))
        return try rankedSearch(
            query, vector: vector, limit: limit,
            scope: String(decoding: scope, as: UTF8.self), vectorModel: nil)
    }

    public func page(id: UUID, number: Int, allowedDocumentIDs: Set<UUID>) throws -> SearchHit? {
        guard allowedDocumentIDs.contains(id), (1...1_000).contains(number) else { return nil }
        let database = try open()
        let statement = try database.statement(
            """
            SELECT display_id, title, page, substr(body, 1, 12000)
            FROM pages JOIN page_text ON pages.rowid = page_text.rowid
            WHERE doc_id = ? AND page = ?
            """)
        try statement.bind([.text(id.uuidString), .integer(Int64(number))])
        return try statement.next() ? Self.hit(from: statement) : nil
    }

    private func rankedSearch(
        _ query: String, vector: [Float]?, limit: Int,
        scope: String?, vectorModel: String?
    ) throws -> [SearchHit] {
        guard limit > 0 else { return [] }
        let query = SearchQuery(String(query.prefix(512)))
        guard !query.terms.isEmpty else { return [] }
        let database = try open()
        return try database.transaction(writing: false) {
            let ranking = SearchRanking(database: database, scope: scope)
            let lexical = try ranking.lexical(query)
            let semantic =
                try vector.flatMap(SearchVector.init).map {
                    try ranking.semantic($0, model: vectorModel)
                } ?? []
            return ranking.combine(lexical, semantic, limit: min(limit, 80))
        }
    }

    private func open() throws -> SearchDatabase {
        try SearchDatabase(url: url, readOnly: readOnly)
    }

    private func openWriter() throws -> SearchDatabase {
        let database = try open()
        try database.execute("PRAGMA secure_delete = ON")
        return database
    }

    private func delete(_ id: UUID, from database: SearchDatabase) throws {
        let binding = [SearchBinding.text(id.uuidString)]
        let content = try database.statement(
            """
            DELETE FROM page_text WHERE rowid IN (SELECT rowid FROM pages WHERE doc_id = ?)
            """)
        try content.write(binding)
        try database.statement(
            """
            DELETE FROM page_identifiers WHERE rowid IN (SELECT rowid FROM pages WHERE doc_id = ?)
            """
        ).write(binding)
        try database.statement("DELETE FROM pages WHERE doc_id = ?").write(binding)
        try database.statement("DELETE FROM vector_models WHERE doc_id = ?").write(binding)
    }

    static func hit(from statement: SearchStatement) -> SearchHit {
        SearchHit(id: statement.text(0), title: statement.text(1), page: statement.integer(2), excerpt: statement.text(3))
    }

    private static func backfillIdentifiers(in database: SearchDatabase) throws {
        let version = try database.statement("PRAGMA user_version")
        guard try version.next(), version.integer(0) == 0 else { return }
        let pages = try database.statement("SELECT rowid, title, body FROM page_text")
        let insert = try database.statement("INSERT INTO page_identifiers(rowid, identifiers) VALUES (?, ?)")
        while try pages.next() {
            try insert.write([
                .integer(Int64(pages.integer(0))),
                .text(SearchIdentifier.indexText(title: pages.text(1), body: pages.text(2))),
            ])
        }
        try database.execute("PRAGMA user_version = 1")
    }
}
