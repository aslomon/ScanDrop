import Foundation
import Observation
import ScanCore

@Observable @MainActor
final class ModelLibrary {
    private(set) var capacity = LocalModelCapacity()
    private(set) var directModels = LocalDirectModel.allCases.filter(\.isInstalled)
    private(set) var download: LocalDirectModel?
    private(set) var downloadTask: Task<Void, Never>?
    private(set) var downloadProgress = 0.0
    private(set) var downloadFailure: String?
    func refreshModels() {
        capacity = LocalModelCapacity()
        directModels = LocalDirectModel.allCases.filter(\.isInstalled)
    }

    func startDownload(_ candidate: LocalDirectModel) {
        guard download == nil else { return }
        downloadFailure = nil
        downloadProgress = 0
        download = candidate
        downloadTask = Task { await install(candidate) }
    }

    func cancelDownload() {
        downloadTask?.cancel()
    }

    func install(_ candidate: LocalDirectModel) async {
        defer {
            download = nil
            downloadTask = nil
            refreshModels()
        }
        do {
            try await LocalModelDownload.shared.install(candidate) { progress in
                await MainActor.run {
                    if download == candidate { downloadProgress = progress }
                }
            }
        } catch {
            if !Task.isCancelled {
                downloadFailure = L("Download für %@ fehlgeschlagen: %@", candidate.name, error.localizedDescription)
            }
        }
    }

}

extension Preferences {
    static let adaptive = "direct/automatic"

    static func rankedSummaries(using capacity: LocalModelCapacity) -> [LocalDirectModel] {
        let lowStorage = (capacity.disk ?? 0) < 4_294_967_296
        return lowStorage ? [.liquid, .qwen, .qwenLarge] : [.liquid, .qwenLarge, .qwen]
    }

    static let rankedSearch: [LocalDirectModel] = [.embeddingGemma, .qwenEmbedding, .nomic]

    static func automaticModel(using capacity: LocalModelCapacity) -> LocalDirectModel? {
        rankedSummaries(using: capacity).first { $0.isInstalled && capacity.fits($0) }
    }

    var resolved: Preferences {
        guard model == Self.adaptive else { return self }
        var copy = self
        copy.model = Self.automaticModel(using: LocalModelCapacity())?.id ?? ""
        return copy
    }
}
