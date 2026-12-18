import Darwin
import Foundation

struct LocalStudioCatalog: Sendable {
    struct InstalledModel: Decodable, Sendable {
        let modelKey: String
        let type: String
        let sizeBytes: Int64
        let deviceIdentifier: String?

        enum CodingKeys: String, CodingKey {
            case modelKey, type, sizeBytes, deviceIdentifier
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            modelKey = try container.decode(String.self, forKey: .modelKey)
            type = try container.decode(String.self, forKey: .type)
            sizeBytes = try container.decode(Int64.self, forKey: .sizeBytes)
            guard container.contains(.deviceIdentifier) else { throw LocalStudioError.catalogUnavailable }
            deviceIdentifier = try container.decodeIfPresent(String.self, forKey: .deviceIdentifier)
        }
    }

    private struct LinkStatus: Decodable, Sendable {
        let status: String
        let issues: [String]
    }

    private struct ServerStatus: Decodable, Sendable {
        let running: Bool
        let port: Int?
    }

    func installed() async throws -> [InstalledModel] {
        try await command(["ls", "--json"])
    }

    func requireLocalRouting() async throws {
        let status: LinkStatus = try await command(["link", "status", "--json"])
        guard status.status == "offline",
            status.issues.contains("deviceDisabled") || status.issues.contains("notLoggedIn")
        else { throw LocalStudioError.linkEnabled }
    }

    func requireServerPort(_ port: Int) async throws {
        let status: ServerStatus = try await command(["server", "status", "--json"])
        guard status.running, status.port == port else { throw LocalStudioError.catalogUnavailable }
    }

    private func command<Value: Decodable & Sendable>(_ arguments: [String]) async throws -> Value {
        let work = Task.detached(priority: .utility) { () throws -> Value in
            try Task.checkCancellation()
            return try Self.readCLI(arguments)
        }
        return try await withTaskCancellationHandler {
            let value = try await work.value
            try Task.checkCancellation()
            return value
        } onCancel: {
            work.cancel()
        }
    }

    private static func readCLI<Value: Decodable>(_ arguments: [String]) throws -> Value {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".lmstudio/bin/lms")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw LocalStudioError.catalogUnavailable }

        let deadline = DispatchSource.makeTimerSource()
        deadline.schedule(deadline: .now() + .seconds(4))
        deadline.setEventHandler {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        deadline.resume()
        defer { deadline.cancel() }

        let limit = 1_000_000
        let output = pipe.fileHandleForReading
        defer { try? output.close() }
        var data = Data()
        while let chunk = try output.read(upToCount: 16_384), !chunk.isEmpty {
            guard data.count <= limit - chunk.count else {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                throw LocalStudioError.catalogUnavailable
            }
            data.append(chunk)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0, let value = try? JSONDecoder().decode(Value.self, from: data)
        else { throw LocalStudioError.catalogUnavailable }
        return value
    }
}

enum LocalStudioError: LocalizedError {
    case catalogUnavailable
    case linkEnabled

    var errorDescription: String? {
        switch self {
        case .catalogUnavailable: L("Der lokale LM-Studio-Katalog konnte nicht bestätigt werden.")
        case .linkEnabled: L("LM Link kann Anfragen an andere Geräte weiterleiten. Für lokale KI muss LM Link deaktiviert sein.")
        }
    }
}
