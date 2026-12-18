import Foundation
import Synchronization

extension FolderDiscovery {
    // A protected directory can hold openat inside macOS even after Swift task cancellation.
    // Allow one targeted retry without accumulating blocked threads on subsequent searches.
    private static let slots = Mutex(2)

    private static func reserve() -> Bool {
        slots.withLock { count in
            guard count > 0 else { return false }
            count -= 1
            return true
        }
    }

    static func search(home: URL, selected: URL?, excluded: [URL]) async throws -> FolderDiscoveryResult {
        try Task.checkCancellation()
        guard reserve() else {
            return FolderDiscoveryResult(folders: [], inaccessible: true, limited: true)
        }
        let (results, continuation) = AsyncThrowingStream<FolderDiscoveryResult, Error>.makeStream(
            bufferingPolicy: .bufferingNewest(1))
        let worker = Task.detached(priority: .utility) {
            defer { slots.withLock { $0 += 1 } }
            do {
                try Task.checkCancellation()
                var discovery = FolderDiscovery(home: home, selected: selected, excluded: excluded)
                let complete = try discovery.scan { folders in
                    continuation.yield(FolderDiscoveryResult(folders: folders, inaccessible: true, limited: true))
                }
                continuation.yield(complete)
                continuation.finish()
            } catch { continuation.finish(throwing: error) }
        }
        let timeout = Task {
            try await Task.sleep(for: .seconds(4))
            continuation.finish()
        }
        defer {
            timeout.cancel()
            worker.cancel()
        }
        var latest = FolderDiscoveryResult(folders: [], inaccessible: true, limited: true)
        for try await snapshot in results { latest = snapshot }
        try Task.checkCancellation()
        return latest
    }
}
