import Darwin
import Foundation

actor LocalDirectRuntime {
    static let shared = LocalDirectRuntime()
    private var running = false

    func run<Reply: Sendable>(
        _ model: LocalDirectModel,
        perform: @Sendable (LocalAITransport, String) async throws -> Reply
    ) async throws -> Reply {
        try Task.checkCancellation()
        let deadline = ContinuousClock.now.advanced(by: .seconds(90))
        while running {
            guard ContinuousClock.now < deadline else { throw LocalAIError.directBusy }
            try await Task.sleep(for: .milliseconds(150))
        }
        guard model.isInstalled, let executable = LocalDirectModel.executableURL() else {
            throw LocalAIError.directUnavailable
        }
        running = true
        defer { running = false }

        let port = try unusedLoopbackPort()
        let token = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
        let key = try LocalDirectKey(token)
        defer { key.remove() }

        let transport = try LocalAITransport(port: port, bearerToken: token)
        defer { transport.close() }
        let process = try launch(executable, model: model, port: port, key: key.path)
        defer { stop(process) }

        try await requireReady(process, transport: transport, modelID: model.rawValue)
        key.remove()
        try Task.checkCancellation()
        guard process.isRunning else { throw LocalAIError.directStartupFailed }
        return try await perform(transport, model.rawValue)
    }

    private func launch(_ executable: URL, model: LocalDirectModel, port: Int, key: String) throws -> Process {
        let process = Process()
        process.executableURL = executable
        process.arguments =
            [
                "--model", model.modelURL.path, "--alias", model.rawValue,
                "--host", "127.0.0.1", "--port", String(port), "--api-key-file", key,
                "--offline", "--no-webui", "--no-slots", "--log-disable",
                "--parallel", "1", "--threads", "4", "--threads-http", "2", "--timeout", "45",
            ] + (model == .graniteVision ? [] : ["--no-mmproj"]) + model.arguments
        process.environment = ["PATH": "/usr/bin:/bin", "TMPDIR": FileManager.default.temporaryDirectory.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            return process
        } catch {
            throw LocalAIError.directStartupFailed
        }
    }

    private func requireReady(_ process: Process, transport: LocalAITransport, modelID: String) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(30))
        while process.isRunning && ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if let health: LocalDirectHealth = try? await transport.get(
                "/health", limit: 1_024, timeout: 1, authenticated: false
            ), health.status == "ok" {
                guard process.isRunning, ownsListener(process, port: transport.port) else {
                    throw LocalAIError.directStartupFailed
                }
                try await verifyAuthorization(transport, modelID: modelID)
                return
            }
            try await Task.sleep(for: .milliseconds(150))
        }
        throw LocalAIError.directStartupFailed
    }

    private func verifyAuthorization(_ transport: LocalAITransport, modelID: String) async throws {
        do {
            let _: LocalDirectListing = try await transport.get(
                "/v1/models", limit: 16_384, timeout: 1, authenticated: false
            )
            throw LocalAIError.directStartupFailed
        } catch LocalAIError.httpStatus(401) {
            let listing: LocalDirectListing = try await transport.get("/v1/models", limit: 16_384, timeout: 1)
            guard listing.data.map(\.id) == [modelID] else { throw LocalAIError.directStartupFailed }
        }
    }

    private func ownsListener(_ server: Process, port: Int) -> Bool {
        let inspector = Process()
        inspector.executableURL = URL(filePath: "/usr/sbin/lsof")
        inspector.arguments = [
            "-nP", "-a", "-p", String(server.processIdentifier), "-iTCP@127.0.0.1:\(port)", "-sTCP:LISTEN", "-t",
        ]
        inspector.standardInput = FileHandle.nullDevice
        inspector.standardOutput = FileHandle.nullDevice
        inspector.standardError = FileHandle.nullDevice
        do {
            try inspector.run()
            inspector.waitUntilExit()
            return inspector.terminationStatus == 0
        } catch {
            return false
        }
    }

    private func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        for _ in 0..<20 {
            if !process.isRunning { return }
            usleep(25_000)
        }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        process.waitUntilExit()
    }

    private func unusedLoopbackPort() throws -> Int {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw LocalAIError.directStartupFailed }
        defer { Darwin.close(descriptor) }
        var address = sockaddr_in()
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        address.sin_len = UInt8(size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr = in_addr(s_addr: in_addr_t(INADDR_LOOPBACK).bigEndian)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, size) }
        }
        guard bound == 0 else { throw LocalAIError.directStartupFailed }
        var length = size
        let named = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        }
        guard named == 0 else { throw LocalAIError.directStartupFailed }
        return Int(UInt16(bigEndian: address.sin_port))
    }
}

private struct LocalDirectKey {
    let path: String

    init(_ token: String) throws {
        let template = FileManager.default.temporaryDirectory.appending(path: "scandrop-key-XXXXXX").path
        var name = template.utf8CString
        let descriptor = name.withUnsafeMutableBufferPointer { buffer -> Int32 in
            guard let start = buffer.baseAddress else { return -1 }
            return mkstemp(start)
        }
        guard descriptor >= 0 else { throw LocalAIError.directStartupFailed }
        path = String(decoding: name.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try file.write(contentsOf: Data((token + "\n").utf8))
            try file.close()
        } catch {
            remove()
            throw LocalAIError.directStartupFailed
        }
    }

    func remove() {
        _ = unlink(path)
    }
}

private struct LocalDirectHealth: Decodable {
    let status: String
}

private struct LocalDirectListing: Decodable {
    struct Model: Decodable {
        let id: String
    }

    let data: [Model]
}
