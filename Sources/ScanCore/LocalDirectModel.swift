import Foundation

public enum LocalDirectModel: String, CaseIterable, Identifiable, Sendable {
    case qwenSmall = "direct/qwen-0.8b"
    case liquid = "direct/lfm3-1.7b"
    case qwen = "direct/qwen-2b"
    case qwenLarge = "direct/qwen-4b"
    case nomic = "direct/nomic"
    case qwenEmbedding = "direct/qwen-embedding-0.6b"

    case embeddingGemma = "direct/embeddinggemma-2"
    case graniteVision = "direct/granite-vision-5"

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .liquid: "LFM3 1.7B"
        case .embeddingGemma: "EmbeddingGemma 2"
        case .graniteVision: "Granite Vision 5.0 4B"
        case .qwenSmall: "Qwen3.5 0.8B"
        case .qwen: "Qwen3.5 2B"
        case .qwenLarge: "Qwen3.5 4B"
        case .nomic: "Nomic Embed Text v1.5"
        case .qwenEmbedding: "Qwen3 Embedding 0.6B"
        }
    }

    public var isEmbedding: Bool { purpose == .embedding }

    var purpose: LocalAIModels.Purpose {
        switch self {
        case .liquid, .qwenSmall, .qwen, .qwenLarge, .graniteVision: .llm
        case .nomic, .qwenEmbedding, .embeddingGemma: .embedding
        }
    }

    // Conservative system RAM estimates for these files at ScanDrop's context limits.
    public var suggestedMemory: Int64 {
        let gibibytes: Int64
        switch self {
        case .qwenSmall, .liquid, .nomic, .qwenEmbedding, .embeddingGemma: gibibytes = 8
        case .qwen: gibibytes = 12
        case .graniteVision, .qwenLarge: gibibytes = 16
        }
        return gibibytes * 1_073_741_824
    }

    public var downloadBytes: Int64 { artifacts.reduce(0) { $0 + $1.bytes } }

    var modelURL: URL {
        if self == .nomic, !matchesInstalledFile(at: managedURL) {
            let bundled = FileManager.default.homeDirectoryForCurrentUser.appending(
                path: ".lmstudio/.internal/bundled-models/nomic-ai/nomic-embed-text-v1.5-GGUF")
            return bundled.appending(path: artifact.filename)
        }
        return managedURL
    }

    var managedURL: URL { Self.modelDirectory.appending(path: artifact.filename) }

    static var modelDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/share/ScanDrop/Models")
    }

    var arguments: [String] {
        switch self {
        case .graniteVision:
            ["--ctx-size", "8192", "--mmproj", managedURL(for: Self.projector).path, "--jinja"]
        case .liquid, .qwenSmall, .qwen, .qwenLarge: ["--ctx-size", "8192", "--reasoning", "off"]
        case .nomic, .qwenEmbedding, .embeddingGemma:
            ["--ctx-size", "4096", "--batch-size", "4096", "--ubatch-size", "4096", "--embedding"]
        }
    }

    public var isInstalled: Bool {
        guard matchesInstalledFile(at: modelURL) else { return false }
        return self != .graniteVision || contains(Self.projector)
    }

    func managedURL(for part: LocalModelArtifact) -> URL {
        let filename = part.filename == Self.projector.filename ? "granite-vision-5-" + part.filename : part.filename
        return Self.modelDirectory.appending(path: filename)
    }

    func contains(_ part: LocalModelArtifact) -> Bool {
        guard let values = try? managedURL(for: part).resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]) else {
            return false
        }
        return values.isRegularFile == true && Int64(values.fileSize ?? 0) == part.bytes
    }

    private func matchesInstalledFile(at url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]) else { return false }
        return values.isRegularFile == true && Int64(values.fileSize ?? 0) == artifact.bytes
    }

    static func availableIDs() -> [String] {
        guard executableURL() != nil else { return [] }
        return allCases.filter(\.isInstalled).map(\.rawValue).sorted()
    }

    static func executableURL() -> URL? {
        let files = FileManager.default
        let backends = files.homeDirectoryForCurrentUser.appending(path: ".lmstudio/extensions/backends")
        let installed = (try? files.contentsOfDirectory(at: backends, includingPropertiesForKeys: nil)) ?? []
        let builds = installed.filter { $0.lastPathComponent.hasPrefix("llama.cpp-mac-arm64-apple-metal-advsimd-") }
            .sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedDescending }
        let candidates =
            builds.map { $0.appending(path: "llama-server") }
            + [URL(filePath: "/opt/homebrew/bin/llama-server")]
        return candidates.first { files.isExecutableFile(atPath: $0.path) }
    }
}

public extension LocalAI {
    static var directModels: [String] { LocalDirectModel.availableIDs() }
}
