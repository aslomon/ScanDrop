import Foundation

enum LocalAIError: LocalizedError {
    case invalidInput
    case invalidReply
    case invalidEvidence
    case unverifiedModel
    case tooLarge
    case httpStatus(Int)
    case directUnavailable
    case directBusy
    case directStartupFailed

    var errorDescription: String? {
        switch self {
        case .invalidInput: L("Die Eingabe für die lokale KI ist leer oder überschreitet das Limit.")
        case .invalidReply: L("Die lokale KI hat eine ungültige Antwort geliefert.")
        case .invalidEvidence: L("Die lokale KI konnte ihre Angaben auf der genannten Seite nicht belegen.")
        case .unverifiedModel: L("Das Modell konnte auf dem lokalen Server nicht als installiert bestätigt werden.")
        case .tooLarge: L("Die Antwort der lokalen KI überschreitet das Größenlimit.")
        case .httpStatus(let code): L("Der lokale Modellserver meldet HTTP %lld.", code)
        case .directUnavailable: L("Das direkte lokale Modell oder llama-server fehlt.")
        case .directBusy: L("Das direkte lokale Modell bearbeitet bereits einen Auftrag.")
        case .directStartupFailed: L("Der direkte lokale Modellserver konnte nicht sicher gestartet werden.")
        }
    }
}

struct LocalAITransport: Sendable {
    let port: Int
    private let session: URLSession
    private let bearerToken: String?

    init(port: Int, bearerToken: String? = nil) throws {
        guard (1...65_535).contains(port) else { throw LocalAIError.invalidInput }
        self.port = port
        self.bearerToken = bearerToken
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [
            "HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0,
            "ProxyAutoConfigEnable": 0, "ProxyAutoDiscoveryEnable": 0,
            "ExceptionsList": ["127.0.0.1"],
        ]
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 45
        configuration.timeoutIntervalForResource = 90
        session = URLSession(configuration: configuration, delegate: LoopbackSessionDelegate(), delegateQueue: nil)
    }

    func get<Reply: Decodable>(
        _ path: String, limit: Int, timeout: TimeInterval? = nil, authenticated: Bool = true
    ) async throws -> Reply {
        try await request(path, body: nil, limit: limit, timeout: timeout, authenticated: authenticated)
    }

    func post<Body: Encodable, Reply: Decodable>(_ path: String, body: Body, limit: Int) async throws -> Reply {
        let encoder = JSONEncoder()
        if bearerToken != nil { encoder.outputFormatting = .sortedKeys }
        return try await request(path, body: encoder.encode(body), limit: limit)
    }

    func close() {
        session.finishTasksAndInvalidate()
    }

    private func request<Reply: Decodable>(
        _ path: String, body: Data?, limit: Int, timeout: TimeInterval? = nil, authenticated: Bool = true
    ) async throws -> Reply {
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = port
        components.path = path
        guard let url = components.url else { throw LocalAIError.invalidInput }
        var request = URLRequest(url: url)
        if let timeout { request.timeoutInterval = timeout }
        if authenticated, let bearerToken {
            request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }

        let (bytes, response) = try await session.bytes(for: request)
        var finished = false
        defer { if !finished { bytes.task.cancel() } }
        guard let http = response as? HTTPURLResponse, http.url == url else { throw LocalAIError.invalidReply }
        guard http.statusCode == 200 else { throw LocalAIError.httpStatus(http.statusCode) }
        guard response.expectedContentLength <= limit else { throw LocalAIError.tooLarge }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw LocalAIError.tooLarge }
            data.append(byte)
        }
        finished = true
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw LocalAIError.invalidReply }
        return reply
    }
}

private final class LoopbackSessionDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
