import CryptoKit
import Darwin
import Foundation
import Synchronization

public actor LocalModelDownload {
    public static let shared = LocalModelDownload()
    private var active = false

    public func install(_ model: LocalDirectModel, progress: @Sendable (Double) async -> Void) async throws {
        try Task.checkCancellation()
        if model.isInstalled { return }
        guard !active else { throw DownloadError.active }
        guard LocalModelCapacity().hasSpace(for: model) else { throw DownloadError.space }
        active = true
        defer { active = false }

        let total = Double(model.downloadBytes)
        var transferred = 0.0
        for artifact in model.artifacts {
            let offset = transferred
            if !model.contains(artifact) {
                try await installPart(artifact, for: model) { fraction in
                    await progress((offset + fraction * Double(artifact.bytes)) / total)
                }
            }
            transferred += Double(artifact.bytes)
        }
    }

    private func installPart(
        _ artifact: LocalModelArtifact, for model: LocalDirectModel, progress: @Sendable (Double) async -> Void
    ) async throws {
        guard let source = artifact.url else { throw DownloadError.invalidFile }
        let files = FileManager.default
        let staging = LocalDirectModel.modelDirectory.appending(
            path: ".download-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: staging, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: staging) }
        let partial = staging.appending(path: "model.partial")
        guard files.createFile(atPath: partial.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw DownloadError.storage
        }

        let handle = try FileHandle(forWritingTo: partial)
        try await transfer(artifact, from: source, into: handle, progress: progress)
        try Task.checkCancellation()
        // A hard link publishes the verified file atomically and fails if the destination already exists.
        guard link(partial.path, model.managedURL(for: artifact).path) == 0 else {
            throw DownloadError.storage
        }
    }

    private func transfer(
        _ artifact: LocalModelArtifact,
        from source: URL,
        into file: FileHandle,
        progress: @Sendable (Double) async -> Void
    ) async throws {
        let (updates, continuation) = AsyncThrowingStream<Double, Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let delegate = ModelTransfer(artifact: artifact, file: file, updates: continuation)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 45
        configuration.timeoutIntervalForResource = 1_800
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: source)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        try Task.checkCancellation()
        session.dataTask(with: request).resume()
        for try await fraction in updates {
            try Task.checkCancellation()
            await progress(fraction)
        }
    }
}

private enum DownloadError: LocalizedError {
    case active, space, invalidFile, storage

    var errorDescription: String? {
        switch self {
        case .active: L("Es läuft bereits ein Modelldownload.")
        case .space: L("Auf dem Modellvolume ist nicht genug Platz frei.")
        case .invalidFile: L("Die Modelldatei konnte nicht verifiziert werden.")
        case .storage: L("Die Modelldatei konnte nicht gespeichert werden.")
        }
    }
}

private final class ModelTransfer: NSObject, URLSessionDataDelegate {
    private struct TransferState {
        var received: Int64 = 0
        var checksum = SHA256()
        var lastPercent = 0
        var failure: (any Error)?
    }

    private let state = Mutex(TransferState())
    private let artifact: LocalModelArtifact
    private let file: FileHandle
    private let updates: AsyncThrowingStream<Double, Error>.Continuation

    init(artifact: LocalModelArtifact, file: FileHandle, updates: AsyncThrowingStream<Double, Error>.Continuation) {
        self.artifact = artifact
        self.file = file
        self.updates = updates
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(Self.allowed(request.url) ? request : nil)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let length = response.expectedContentLength
        guard let response = response as? HTTPURLResponse, response.statusCode == 200,
            Self.allowed(response.url), length == -1 || length == artifact.bytes
        else {
            state.withLock { $0.failure = DownloadError.invalidFile }
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        do {
            try state.withLock {
                guard $0.failure == nil, Int64(data.count) <= artifact.bytes - $0.received else {
                    throw DownloadError.invalidFile
                }
                try file.write(contentsOf: data)
                $0.received += Int64(data.count)
                $0.checksum.update(data: data)
                let percent = Int($0.received * 100 / artifact.bytes)
                if percent > $0.lastPercent {
                    $0.lastPercent = percent
                    updates.yield(Double(percent) / 100)
                }
            }
        } catch {
            state.withLock { if $0.failure == nil { $0.failure = error } }
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        do {
            let hash = try state.withLock { state in
                if let failure = state.failure ?? error { throw failure }
                guard state.received == artifact.bytes else { throw DownloadError.invalidFile }
                return state.checksum.finalize().map { String(format: "%02x", $0) }.joined()
            }
            guard hash == artifact.sha256 else { throw DownloadError.invalidFile }
            try file.synchronize()
            try file.close()
            updates.finish()
        } catch {
            try? file.close()
            updates.finish(throwing: error)
        }
    }

    private static func allowed(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
            let host = url.host(percentEncoded: false)
        else { return false }
        return ["huggingface.co", "cas-bridge.xethub.hf.co", "cdn-lfs.hf.co", "cdn-lfs-us-1.hf.co", "cdn-lfs-eu-1.hf.co"]
            .contains(host) || host.hasSuffix(".cdn.hf.co")
    }
}
