import Foundation

/// A one-page request. There is deliberately no filesystem or library access here.
public struct OpenAIClient: Sendable {
    private let token: String

    public init(token: String) throws {
        let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (16...512).contains(value.utf8.count), value.hasPrefix("sk-"),
            value.utf8.allSatisfy({ (33...126).contains($0) })
        else { throw Failure(L("Prüfe das Format des API-Schlüssels.")) }
        self.token = value
    }

    public func models() async throws -> [String] {
        let reply: Catalog = try await request(body: nil)
        let candidates = Set(reply.data.map(\.id).filter(Self.isTextCandidate))
        return candidates.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
    }

    public static func isTextCandidate(_ name: String) -> Bool {
        guard name.hasPrefix("gpt-"), name.count <= 80,
            name.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || [45, 46, 95].contains($0) })
        else { return false }
        let excluded = ["audio", "image", "transcribe", "realtime", "tts", "search", "codex", "instruct", "preview", "turbo"]
        return !excluded.contains(where: name.contains) && !name.hasPrefix("gpt-3")
    }

    public func analyze(model: String, page: Int, text: String) async throws -> Analysis {
        guard Self.isTextCandidate(model), (1...1_000).contains(page), (1...12_000).contains(text.utf8.count)
        else { throw Failure(L("Prüfe Modell und Textauszug.")) }
        let source = try JSONEncoder().encode([Excerpt(page: page, text: text)])
        let payload = Payload(model: model, input: String(decoding: source, as: UTF8.self))
        let reply: Response = try await request(body: JSONEncoder().encode(payload))
        let messages = reply.output.filter { $0.type == "message" }.flatMap { $0.content ?? [] }
        guard reply.status == "completed", messages.count == 1, let message = messages.first,
            message.type == "output_text", let content = message.text, content.utf8.count <= 12_000
        else { throw Failure(L("OpenAI hat keine vollständige Analyse geliefert.")) }
        do {
            return try LocalAI.checkedCloudAnalysis(content, input: text, page: page)
        } catch {
            throw Failure(L("Die Belegstellen passen nicht zum gesendeten Auszug."))
        }
    }

    private func request<Reply: Decodable>(body: Data?) async throws -> Reply {
        let endpoint = body == nil ? "https://api.openai.com/v1/models" : "https://api.openai.com/v1/responses"
        guard let url = URL(string: endpoint) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 90
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.url == url else { throw URLError(.badServerResponse) }
        guard http.statusCode == 200 else {
            throw Failure(L("OpenAI meldet HTTP %lld. Prüfe Schlüssel, Modell und Guthaben.", http.statusCode))
        }
        let limit = body == nil ? 1_000_000 : 128_000
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        try Task.checkCancellation()
        return try JSONDecoder().decode(Reply.self, from: data)
    }

    private struct Failure: LocalizedError {
        var errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) { completionHandler(nil) }
    }

    private struct Catalog: Decodable {
        struct Model: Decodable { let id: String }
        let data: [Model]
    }

    private struct Excerpt: Encodable {
        let page: Int
        let text: String
    }

    private struct Payload: Encodable {
        struct Text: Encodable {
            struct Format: Encodable {
                let type = "json_schema"
                let name = "document_analysis"
                let strict = true
                let schema = ResponseFormat.Definition.Schema(direct: false)
            }
            let format = Format()
        }
        let model: String
        let input: String
        let store = false
        let instructions = LocalAI.cloudInstructions
        let max_output_tokens = 2048
        let text = Text()
    }

    private struct Response: Decodable {
        struct Output: Decodable {
            struct Part: Decodable {
                let type: String
                let text: String?
            }
            let type: String
            let content: [Part]?
        }
        let status: String
        let output: [Output]
    }
}
