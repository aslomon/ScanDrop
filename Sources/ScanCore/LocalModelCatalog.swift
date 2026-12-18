import Foundation

struct LocalModelArtifact {
    let repository: String
    let revision: String
    let filename: String
    let bytes: Int64
    let sha256: String

    var url: URL? { URL(string: "https://huggingface.co/\(repository)/resolve/\(revision)/\(filename)") }
}

extension LocalDirectModel {
    // Exact sizes and SHA-256 object IDs from the publishers' pinned Hugging Face trees.
    static let projector = LocalModelArtifact(
        repository: "ibm-granite/granite-vision-5.0-4b-GGUF", revision: "ece35908dd121d0c881e24aab3808aac13653b67",
        filename: "mmproj-model-bf16.gguf", bytes: 1_164_118_464,
        sha256: "1b407f55d5659e6e50e58c02540b47b956d60b20b369460341b3003eec0127ef")

    var artifacts: [LocalModelArtifact] { self == .graniteVision ? [artifact, Self.projector] : [artifact] }

    var artifact: LocalModelArtifact {
        switch self {
        case .graniteVision:
            LocalModelArtifact(
                repository: "ibm-granite/granite-vision-5.0-4b-GGUF", revision: "ece35908dd121d0c881e24aab3808aac13653b67",
                filename: "granite-vision-5.0-4b-Q4_K_M.gguf", bytes: 2_099_508_800,
                sha256: "8cb1bfa5965ae5c5693c3d648287f512c70319a2c3fc56841c4abea7247622f9")
        case .liquid:
            LocalModelArtifact(
                repository: "LiquidAI/LFM3-1.7B-GGUF", revision: "cd0c74c575b5c416f3011b5b4c298077f26ca8c2",
                filename: "LFM3-1.7B-Q4_K_M.gguf", bytes: 1_099_627_808,
                sha256: "3793e1e6e2266919d6e015287221b41100175a98eddaba92e111aed3b05c93c4")
        case .embeddingGemma:
            LocalModelArtifact(
                repository: "ggml-org/embeddinggemma-2-GGUF", revision: "6ea3e3a309d12a4779cfda98b8c19800d2d5da71",
                filename: "embeddinggemma-2-Q8_0.gguf", bytes: 309_855_456,
                sha256: "2188ac1deca4b77dffefd603c2776a9d76d9d74ec01841392982ebb840b09135")
        case .qwenSmall:
            LocalModelArtifact(
                repository: "ggml-org/Qwen3.5-0.8B-GGUF", revision: "1c0b5292de5ccd62235595d1557c0d70d46c3d9d",
                filename: "Qwen3.5-0.8B-Q4_0.gguf", bytes: 563_036_064,
                sha256: "57d1997790d1744fba5b40a7317df71ea5e2acee28c47e78f0cce39c0703f8cf")
        case .qwen:
            LocalModelArtifact(
                repository: "lmstudio-community/Qwen3.5-2B-GGUF", revision: "bb84e11355a036e28f080c7793fa6d22b7c4e344",
                filename: "Qwen3.5-2B-Q4_K_M.gguf", bytes: 1_270_808_032,
                sha256: "0bfe35afc9f05b7fac3fa04925e051ac7939a42a8a17ea11afc99701bea826cc")
        case .qwenLarge:
            LocalModelArtifact(
                repository: "lmstudio-community/Qwen3.5-4B-GGUF", revision: "f9f88ac3e234be915e23811a6d28ea287bdb927e",
                filename: "Qwen3.5-4B-Q4_K_M.gguf", bytes: 2_707_513_696,
                sha256: "25082a7dd3776cc3c741c6347d3bd04523f05796607b3fbc32fa3a25dfa1418c")
        case .nomic:
            LocalModelArtifact(
                repository: "nomic-ai/nomic-embed-text-v1.5-GGUF", revision: "0188c9bf409793f810680a5a431e7b899c46104c",
                filename: "nomic-embed-text-v1.5.Q4_K_M.gguf", bytes: 84_106_624,
                sha256: "d4e388894e09cf3816e8b0896d81d265b55e7a9fff9ab03fe8bf4ef5e11295ac")
        case .qwenEmbedding:
            LocalModelArtifact(
                repository: "Qwen/Qwen3-Embedding-0.6B-GGUF", revision: "370f27d7550e0def9b39c1f16d3fbaa13aa67728",
                filename: "Qwen3-Embedding-0.6B-Q8_0.gguf", bytes: 639_150_592,
                sha256: "06507c7b42688469c4e7298b0a1e16deff06caf291cf0a5b278c308249c3e439")
        }
    }
}

public struct LocalModelCapacity: Sendable {
    public let memory = Int64(clamping: ProcessInfo.processInfo.physicalMemory)
    public let disk: Int64?
    public let runtime: String?

    public init() {
        var existingDirectory = LocalDirectModel.modelDirectory
        while !FileManager.default.fileExists(atPath: existingDirectory.path), existingDirectory.path != "/" {
            existingDirectory.deleteLastPathComponent()
        }
        disk = (try? existingDirectory.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?
            .volumeAvailableCapacity.map(Int64.init)
        runtime = LocalDirectModel.executableURL().map { executable in
            let backend = executable.deletingLastPathComponent().lastPathComponent
            return backend.hasPrefix("llama.cpp-") ? "llama.cpp (LM Studio)" : "llama.cpp (Homebrew)"
        }
    }

    public func hasSpace(for model: LocalDirectModel) -> Bool {
        guard let disk else { return false }
        return disk >= model.downloadBytes + 536_870_912
    }

    public func fits(_ model: LocalDirectModel) -> Bool {
        runtime != nil && memory >= model.suggestedMemory && (model.isInstalled || hasSpace(for: model))
    }
}
