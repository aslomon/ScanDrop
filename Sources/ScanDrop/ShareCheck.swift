import ScanCore
import SwiftUI

// Read only the local share registry. Never contact an SMB endpoint or request credentials.
struct ShareRecord: Decodable, Sendable {
    let path: String
    let smbName: String
    let smbGuestAccess: Int
    let smbReadOnly: Int
    let smbSealed: Int
    let smbShared: Int

    static func lookup(_ inbox: URL) throws -> Self? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(filePath: "/usr/sbin/sharing")
        process.arguments = ["-l", "-f", "json"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 4, execute: timeout)
        defer {
            timeout.cancel()
            if process.isRunning { process.terminate() }
        }
        let limit = 2_000_000
        var data = Data()
        while let chunk = try pipe.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
            guard data.count + chunk.count <= limit else { throw Problem(L("Freigabeliste zu groß.")) }
            data.append(chunk)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Problem(L("Lokale Prüfung fehlgeschlagen.")) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let records = try decoder.decode([String: Self].self, from: data)
        return records.values.first {
            $0.smbShared == 1 && URL(filePath: $0.path, directoryHint: .isDirectory).path == inbox.path
        }
    }

    func status(for model: String) -> String {
        if smbGuestAccess != 0 { return L("Gastzugriff aktiv. Bitte vor dem Scannen deaktivieren.") }
        if smbReadOnly != 0 { return L("Die Freigabe erlaubt nur Lesen. Der Scanner muss schreiben können.") }
        if smbSealed == 1 && model.hasPrefix("ScanSnap iX1600") {
            return L("Der iX1600 unterstützt die hier geforderte SMB-Verschlüsselung nicht.")
        }
        return L("SMB-Freigabe „%@“ eingetragen. Prüfe den Empfang mit einem Testscan.", smbName)
    }
}
