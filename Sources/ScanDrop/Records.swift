import CryptoKit
import Foundation
import ScanCore

enum Stage: String, Codable {
    case waiting = "Wartet"
    case processing = "Texterkennung"
    case review = "Zu prüfen"
    case filed = "Abgelegt"
    case failed = "Fehler"
}

struct Receipt: Codable, Identifiable, Sendable {
    var id = UUID().uuidString
    var name: String
    var source: URL
    var stamp: String
    var received = Date()
    var stage: Stage = .waiting
    var scanMode: ScanMode?
    var sourcePages: [Int]?
    var embeddedPageCount: Int?
    var pages = 0
    var firstTextPage: Int?
    var previewPage: Int {
        guard let number = firstTextPage, number > 0, number <= pages else { return 1 }
        return number
    }
    var expected: Int?
    var hash: String?
    var duplicate: String?
    var repeatOf: String?
    var textHash: String?
    var setAside: Bool?
    var sameTextAs: String?
    var similarTo: String?
    var suspectedRepeat: Bool { duplicate != nil || sameTextAs != nil || similarTo != nil }
    var analysis: Analysis?
    var pageFields: PageFields?
    var fieldIssue: String?
    var openAIResult: OpenAIResult?
    var model: String?
    var embedding: String?
    var filedAt: Date?
    var exported: URL?
    var outputHash: String?
    var derivativeHash: String?
    var outputIdentity: String?
    var outputDirectoryIdentity: OriginalArchiveIdentity?
    var archiveIssue: String?
    var undoPending: Bool?
    var pendingRename: Bool?
    var fromInbox: Bool?
    var fromScanner: Bool?
    var archivedOriginal: URL?
    var filingReason: String?
    var nameDecision: NamingProposal?
    var namingExcerpt: String?
    var previousFilings: [FilingRecord]?
    var setupCheck: Bool?
    var aiIssue: String?
    var usedRule: Bool?
    var issue: String?
    var sample = ""
    var folderID: String?
    var isPending: Bool { awaitingAction && (stage == .review || stage == .failed) }
}

struct Folder: Identifiable, Codable, Sendable {
    var id = UUID().uuidString
    var location: URL
    var detail = ""
    var examples: [String: String] = [:]
    var learnedExamples: [String: String]?
    var identity: OriginalArchiveIdentity?
}

struct Preferences: Codable, Sendable {
    var inbox: URL
    var folders: [Folder] = []
    var port = 1234
    var model = ""
    var embedding = ""
    var autoAnalyze = false
    var automaticRules: [FilingRule]?
    var scanner: ScannerProfile?
    var scannerChoices: [ScannerProfile]?
    var testInbox: URL?
    var scanMode: ScanMode?
    var networkDiscovery: Bool?
    var originalArchive: URL?
    var originalArchiveIdentity: OriginalArchiveIdentity?
    var learnedFiling: Bool?
    var alertStyle: ScanAlertStyle?
    var showAlertPreview: Bool?
    var autoFields: Bool?
    var openAIModel: String?
    var naming: NamingPreferences?
    var ai: LocalAI { LocalAI(port: port, model: model, embeddingModel: embedding) }
}

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct Library: Sendable {
    let root: URL
    let index: SearchIndex
    private let writerLease: FileHandle
    private var settings: URL { root.appending(path: "settings.json") }
    private var records: URL { root.appending(path: "receipts") }

    init(directory: URL? = nil) throws {
        let home = URL.applicationSupportDirectory.appending(path: "ScanDrop", directoryHint: .isDirectory)
        let active = ProcessInfo.processInfo.environment["SCANDROP_HOME"]
        root = directory ?? active.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? home
        try Self.create(root)
        let lock = root.appending(path: ".writer.lock")
        let descriptor = open(lock.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_EXLOCK | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else {
            if errno == EWOULDBLOCK { throw Problem(L("Diese Bibliothek ist bereits in ScanDrop geöffnet.")) }
            throw Problem(L("Schreibzugriff auf die Bibliothek nicht verfügbar."))
        }
        writerLease = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        index = try SearchIndex(directory: root)
        for folder in ["receipts", "Inbox"] { try Self.create(root.appending(path: folder)) }
    }

    static func create(_ directory: URL) throws {
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
    }

    func file(_ id: String, _ name: String) -> URL {
        records.appending(path: id).appending(path: name)
    }

    func loadSettings() throws -> Preferences {
        if FileManager.default.fileExists(atPath: settings.path) {
            return try JSONDecoder().decode(Preferences.self, from: Data(contentsOf: settings))
        }
        var initial = Preferences(inbox: root.appending(path: "Inbox", directoryHint: .isDirectory))
        let capacity = LocalModelCapacity()
        if Preferences.automaticModel(using: capacity) != nil { initial.model = Preferences.adaptive }
        initial.embedding = Preferences.rankedSearch.first { $0.isInstalled && capacity.fits($0) }?.id ?? ""
        initial.autoAnalyze = !initial.model.isEmpty || !initial.embedding.isEmpty
        return initial
    }

    func load() throws -> (receipts: [Receipt], unreadable: Int) {
        var unreadable = 0
        let urls = try FileManager.default.contentsOfDirectory(at: records, includingPropertiesForKeys: nil)
        let values = urls.compactMap { url -> Receipt? in
            guard UUID(uuidString: url.lastPathComponent) != nil else { return nil }
            let metadata = url.appending(path: "receipt.json")
            guard FileManager.default.fileExists(atPath: metadata.path) else { return nil }
            do {
                var item = try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: metadata))
                guard item.id == url.lastPathComponent else { throw Problem(L("Ungültige Dokument-ID.")) }
                if item.stage == .processing { item.stage = .waiting }
                try recover(&item)
                if item.pendingRename == true { item = try indexName(item) }
                return item
            } catch {
                unreadable += 1
                return nil
            }
        }.sorted { $0.received > $1.received }
        return (values, unreadable)
    }

    func save(_ item: Receipt) throws {
        let metadata = file(item.id, "receipt.json")
        try Self.create(metadata.deletingLastPathComponent())
        try JSONEncoder().encode(item).write(to: metadata, options: .atomic)
    }

    func save(_ preferences: Preferences) throws {
        try JSONEncoder().encode(preferences).write(to: settings, options: .atomic)
    }

    func pages(_ id: String) throws -> [String] {
        try JSONDecoder().decode([String].self, from: Data(contentsOf: file(id, "pages.json")))
    }

    static func digest(_ url: URL) throws -> String {
        let input = try FileHandle(forReadingFrom: url)
        defer { input.closeFile() }
        var hash = SHA256()
        while let block = try input.read(upToCount: 1_048_576), !block.isEmpty { hash.update(data: block) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
