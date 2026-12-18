import Foundation

struct LocalAIModels: Sendable {
    enum Purpose: String {
        case llm, embedding

        var ollamaCapability: String {
            switch self {
            case .llm: "completion"
            case .embedding: "embedding"
            }
        }
    }

    let transport: LocalAITransport

    func available() async throws -> [String] {
        let models = try await serverModels()
        return Set(models.summary + models.search + models.unclassified).sorted()
    }

    func serverModels() async throws -> (summary: [String], search: [String], unclassified: [String]) {
        switch try await catalog() {
        case .studio(let models):
            return (
                Self.uniqueIDs(models.filter { $0.type == Purpose.llm.rawValue }.map(\.key)),
                Self.uniqueIDs(models.filter { $0.type == Purpose.embedding.rawValue }.map(\.key)),
                []
            )
        case .ollama(let models):
            return ([], [], Self.uniqueIDs(models.filter(\.isInstalled).map(\.name)))
        }
    }

    private static func uniqueIDs(_ names: [String]) -> [String] {
        return Set(names.filter(Self.validIdentifier)).sorted()
    }

    func verified(_ model: String, for purpose: Purpose) async throws -> String {
        guard Self.validIdentifier(model) else { throw LocalAIError.invalidInput }
        switch try await catalog() {
        case .studio(let models):
            guard models.contains(where: { $0.key == model && $0.type == purpose.rawValue }) else {
                throw LocalAIError.unverifiedModel
            }
            return model
        case .ollama(let models):
            let candidate = model.hasSuffix(":local") ? String(model.dropLast(6)) : model
            guard
                models.contains(where: {
                    $0.isInstalled && ($0.name == candidate || $0.name == candidate + ":latest")
                })
            else { throw LocalAIError.unverifiedModel }
            let localModel = candidate + ":local"
            let info: OllamaModelInfo = try await transport.post(
                "/api/show", body: OllamaShowRequest(model: localModel), limit: 1_000_000
            )
            guard info.remote_host?.isEmpty != false, info.remote_model?.isEmpty != false,
                info.capabilities.contains(purpose.ollamaCapability)
            else { throw LocalAIError.unverifiedModel }
            return localModel
        }
    }

    private func catalog() async throws -> Catalog {
        do {
            let listing: StudioListing = try await transport.get("/api/v1/models", limit: 1_000_000)
            let local = LocalStudioCatalog()
            try await local.requireServerPort(transport.port)
            let installed = try await local.installed()
            try await local.requireLocalRouting()
            return .studio(listing.verifiedModels(in: installed))
        } catch LocalAIError.httpStatus(404) {
            let listing: OllamaListing = try await transport.get("/api/tags", limit: 1_000_000)
            return .ollama(listing.models)
        }
    }

    private static func validIdentifier(_ identifier: String) -> Bool {
        guard (1...240).contains(identifier.utf8.count),
            let first = identifier.utf8.first, Self.isAlphaNumeric(first),
            identifier.utf8.allSatisfy({ Self.isAlphaNumeric($0) || [45, 46, 47, 58, 95].contains($0) }),
            !identifier.contains(".."), !identifier.contains("//")
        else { return false }
        let lower = identifier.lowercased()
        return !lower.contains(":cloud") && !lower.contains("-cloud")
    }

    private static func isAlphaNumeric(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
    }
}

private enum Catalog {
    case studio([StudioListing.Model])
    case ollama([OllamaListing.Model])
}

private struct StudioListing: Decodable {
    struct Model: Decodable {
        struct Instance: Decodable {
            let id: String
        }

        let type: String
        let key: String
        let size_bytes: Int64
        let loaded_instances: [Instance]

        var supported: Bool { size_bytes > 0 && ["llm", "embedding"].contains(type) }
    }

    let models: [Model]

    func verifiedModels(in installed: [LocalStudioCatalog.InstalledModel]) -> [Model] {
        let diskKeys = Dictionary(grouping: installed, by: \.modelKey)
        let apiKeys = Dictionary(grouping: models, by: \.key)
        let instanceAliases = Set(
            models.flatMap { model in
                model.loaded_instances.map(\.id).filter { $0 != model.key }
            })
        return models.filter { model in
            guard model.supported, apiKeys[model.key]?.count == 1, !instanceAliases.contains(model.key),
                let matches = diskKeys[model.key], matches.count == 1, let disk = matches.first
            else { return false }
            return disk.deviceIdentifier == nil && disk.sizeBytes > 0 && disk.type == model.type
        }
    }
}

private struct OllamaListing: Decodable {
    struct Model: Decodable {
        let name: String
        let size: Int64
        let remote_host: String?
        let remote_model: String?

        var isInstalled: Bool {
            size > 0 && remote_host?.isEmpty != false && remote_model?.isEmpty != false
        }
    }

    let models: [Model]
}

private struct OllamaShowRequest: Encodable {
    let model: String
}

private struct OllamaModelInfo: Decodable {
    let capabilities: [String]
    let remote_host: String?
    let remote_model: String?
}
