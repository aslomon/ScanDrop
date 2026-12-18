import Foundation

extension LocalAI {
    public func embedPages(_ pages: [String], fallback: String) async throws -> [[Float]] {
        var vectors: [[Float]] = []
        for start in stride(from: 0, to: pages.count, by: 12) {
            try Task.checkCancellation()
            let texts = pages.dropFirst(start).prefix(12).map { page in
                let prefix = embeddingModel == LocalDirectModel.embeddingGemma.id ? "title: none | text: " : ""
                return prefix + String(decoding: (page.isEmpty ? fallback : page).utf8.prefix(3_950), as: UTF8.self)
            }
            vectors += try await embed(texts: texts)
        }
        return vectors
    }

    public func embedQuery(_ text: String) async throws -> [Float]? {
        let prefix: String
        switch LocalDirectModel(rawValue: embeddingModel) {
        case .embeddingGemma: prefix = "task: search result | query: "
        case .qwenEmbedding: prefix = "Instruct: Retrieve relevant documents for the query.\nQuery: "
        default: prefix = ""
        }
        return try await embed(texts: [prefix + String(decoding: text.utf8.prefix(3_900), as: UTF8.self)]).first
    }
}
