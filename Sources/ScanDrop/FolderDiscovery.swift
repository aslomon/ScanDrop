import Darwin
import Foundation

private struct DiscoveryVisit {
    let location: URL
    let level: Int
    var identity: DiscoveryDirectoryIdentity? = nil
    var priority = false
    var isDropbox: Bool { location.lastPathComponent.lowercased().hasPrefix("dropbox") }
}

private struct DiscoveryQueue {
    private var preferred: ArraySlice<DiscoveryVisit> = []
    private var remaining: ArraySlice<DiscoveryVisit>

    init(_ root: URL) {
        remaining = [DiscoveryVisit(location: root, level: 0)]
    }

    mutating func pop() -> DiscoveryVisit? { preferred.popFirst() ?? remaining.popFirst() }

    mutating func append(_ visits: [DiscoveryVisit]) {
        for visit in visits {
            if visit.priority { preferred.append(visit) } else { remaining.append(visit) }
        }
    }
}

struct FolderDiscovery {
    private static let maximumEntries = 8_000
    private static let maximumEntriesPerDirectory = 512
    private static let maximumDepth = 7
    private static let maximumSuggestions = 12

    let home: URL
    let selected: URL?
    let excluded: [URL]
    private var deadline = ContinuousClock.now
    private var visited = Set<DiscoveryDirectoryIdentity>()
    private var blocked = Set<DiscoveryDirectoryIdentity>()
    private var suggestions: [DiscoveredFolder] = []
    private var entries = 0
    private var inaccessible = false
    private var limited = false

    init(home: URL, selected: URL?, excluded: [URL]) {
        self.home = home.standardizedFileURL
        self.selected = selected?.standardizedFileURL
        cloudRoots = ["Library/CloudStorage", "Library/Mobile Documents/com~apple~CloudDocs"].map {
            home.appending(path: $0, directoryHint: .isDirectory).standardizedFileURL
        }
        self.excluded = excluded.flatMap { [$0.standardizedFileURL, $0.resolvingSymlinksInPath().standardizedFileURL] }
        for directory in self.excluded {
            var info = stat()
            if lstat(directory.path, &info) == 0 { blocked.insert(DiscoveryDirectoryIdentity(info)) }
        }
    }

    private let cloudRoots: [URL]

    private var roots: [URL] {
        if let selected { return [selected] }
        return [home.appending(path: "Dropbox")] + cloudRoots + [home.appending(path: "Documents"), home]
    }

    mutating func scan(report: ([DiscoveredFolder]) -> Void = { _ in }) throws -> FolderDiscoveryResult {
        deadline = .now.advanced(by: .seconds(4))
        var queues = roots.map(DiscoveryQueue.init)
        var pending = true
        while pending && !reachedBudget {
            pending = false
            for index in queues.indices {
                try Task.checkCancellation()
                guard !reachedBudget else { break }
                guard let visit = queues[index].pop() else { continue }
                pending = true
                let previous = suggestions.map(\.id)
                let children = scanDirectory(visit)
                if previous != suggestions.map(\.id) { report(suggestions) }
                queues[index].append(children)
            }
        }
        try Task.checkCancellation()
        let current = suggestions.filter { Self.isCurrent($0, home: home) }
        try Task.checkCancellation()
        return FolderDiscoveryResult(folders: current, inaccessible: inaccessible, limited: limited)
    }

    private mutating func scanDirectory(_ visit: DiscoveryVisit) -> [DiscoveryVisit] {
        let root = visit.location
        guard visit.level > 0 || acceptsRoot(root) else { inaccessible = true; return [] }
        let descriptor = Self.openDirectory(root, home: home)
        guard descriptor >= 0 else {
            if root == selected || errno == EACCES || errno == EPERM { inaccessible = true }
            return []
        }
        var filesystem = statfs()
        var info = stat()
        guard fstat(descriptor, &info) == 0, fstatfs(descriptor, &filesystem) == 0,
            filesystem.f_flags & UInt32(MNT_LOCAL) != 0
        else {
            close(descriptor)
            inaccessible = true
            return []
        }
        let identity = DiscoveryDirectoryIdentity(info)
        guard visit.identity == nil || visit.identity == identity,
            !blocked.contains(identity), visited.insert(identity).inserted
        else {
            close(descriptor)
            return []
        }
        return inspectDirectory(visit, descriptor: descriptor, identity: identity)
    }

    private func acceptsRoot(_ root: URL) -> Bool {
        let parts = root.pathComponents
        let homeParts = home.pathComponents
        let knownVolume = parts.count >= 3 && parts.prefix(2) == ["/", "Volumes"]
        let personal = parts.starts(with: homeParts)
        let shared = parts.count >= 4 && parts.prefix(3) == ["/", "Users", "Shared"]
        guard personal || knownVolume || shared else { return false }
        let componentOffset = personal ? homeParts.count : knownVolume ? 2 : 3
        let relative = parts.dropFirst(componentOffset)
        if relative.contains(where: { $0.lowercased() == "library" }) {
            guard cloudRoots.contains(where: { parts.starts(with: $0.pathComponents) }) else { return false }
        }
        return !relative.contains(where: Self.sensitiveName) && !isExcluded(root)
    }

    static func isCurrent(_ folder: DiscoveredFolder, home: URL) -> Bool {
        let descriptor = openDirectory(folder.location, home: home.standardizedFileURL)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        var info = stat()
        var filesystem = statfs()
        return fstat(descriptor, &info) == 0 && !hiddenOrDataless(info)
            && fstatfs(descriptor, &filesystem) == 0 && filesystem.f_flags & UInt32(MNT_LOCAL) != 0
            && folder.directoryIdentity == DiscoveryDirectoryIdentity(info)
    }

    private static func openDirectory(_ root: URL, home: URL) -> Int32 {
        var descriptor = open("/", Self.openFlags)
        var location = URL(filePath: "/", directoryHint: .isDirectory)
        for component in root.pathComponents.dropFirst() {
            guard descriptor >= 0 else { break }
            if Task.isCancelled { close(descriptor); return -1 }
            location.append(path: component, directoryHint: .isDirectory)
            let bridge = location.path == "/Volumes" || location.path == home.appending(path: "Library").path
            var info = stat()
            let safe =
                fstatat(descriptor, component, &info, AT_SYMLINK_NOFOLLOW) == 0
                && info.st_mode & S_IFMT == S_IFDIR && !Self.hiddenOrDataless(info, allowHidden: bridge)
                && Self.available(location, allowHidden: bridge)
            let next = safe ? openat(descriptor, component, Self.openFlags) : -1
            let reason = errno
            close(descriptor)
            descriptor = next
            errno = reason
            if descriptor >= 0 {
                var opened = stat()
                guard fstat(descriptor, &opened) == 0, DiscoveryDirectoryIdentity(opened) == DiscoveryDirectoryIdentity(info),
                    !Self.hiddenOrDataless(opened, allowHidden: bridge)
                else {
                    close(descriptor)
                    return -1
                }
            }
        }
        return descriptor
    }

    private mutating func inspectDirectory(
        _ visit: DiscoveryVisit, descriptor: Int32, identity: DiscoveryDirectoryIdentity
    ) -> [DiscoveryVisit] {
        guard let directory = fdopendir(descriptor) else {
            close(descriptor)
            inaccessible = true
            return []
        }
        defer { closedir(directory) }
        var evidence = FolderEvidence()
        var children: [DiscoveryVisit] = []
        let entryLimit = entries + Self.maximumEntriesPerDirectory
        while !reachedBudget {
            errno = 0
            guard let entry = readdir(directory) else {
                if errno != 0 { inaccessible = true }
                break
            }
            guard let name = Self.name(of: entry), name != ".", name != ".." else { continue }
            guard entries < entryLimit else { limited = true; break }
            entries += 1
            if let child = inspect(name, under: visit, descriptor: descriptor, device: identity.device, evidence: &evidence) {
                children.append(child)
            }
        }
        if canRecommend(visit.location), let folder = evidence.suggestion(visit.location, identity: identity) {
            suggestions.append(folder)
            suggestions.sort { $0.score == $1.score ? $0.location.path < $1.location.path : $0.score > $1.score }
            if suggestions.count > Self.maximumSuggestions { suggestions.removeLast() }
        }
        if visit.location.path == cloudRoots.first?.path {
            return children.filter(\.isDropbox) + children.filter { !$0.isDropbox }
        }
        return children
    }

    private mutating func inspect(
        _ name: String, under parent: DiscoveryVisit, descriptor: Int32, device: dev_t, evidence: inout FolderEvidence
    ) -> DiscoveryVisit? {
        guard !Self.sensitiveName(name) else { return nil }
        var info = stat()
        guard fstatat(descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
            info.st_dev == device, !Self.hiddenOrDataless(info)
        else { return nil }
        let url = parent.location.appending(path: name)
        if info.st_mode & S_IFMT == S_IFREG, url.pathExtension.lowercased() == "pdf", Self.available(url) {
            evidence.record(name)
        }
        guard info.st_mode & S_IFMT == S_IFDIR, name.lowercased() != "library", !isExcluded(url),
            Self.available(url)
        else { return nil }
        let identity = DiscoveryDirectoryIdentity(info)
        guard !blocked.contains(identity), !visited.contains(identity) else { return nil }
        guard parent.level < Self.maximumDepth else { limited = true; return nil }
        let priority = DiscoveryTopic.match(name) != nil || parent.location.path == cloudRoots.first?.path
        return DiscoveryVisit(location: url, level: parent.level + 1, identity: identity, priority: priority)
    }

    private var reachedBudget: Bool {
        mutating get {
            if Task.isCancelled || entries >= Self.maximumEntries || ContinuousClock.now >= deadline {
                limited = true
                return true
            }
            return false
        }
    }

    private func isExcluded(_ url: URL) -> Bool {
        excluded.contains { Self.components(url).starts(with: Self.components($0)) }
    }

    private func canRecommend(_ url: URL) -> Bool {
        let components = Self.components(url)
        if url.path == home.path || cloudRoots.contains(where: { $0.path == url.path }) { return false }
        if components.count <= 3 && components.prefix(2) == ["/", "volumes"] { return false }
        return !excluded.contains { Self.components($0).starts(with: components) }
    }

    private static func components(_ url: URL) -> [String] {
        let parts = url.standardizedFileURL.pathComponents.map { $0.precomposedStringWithCanonicalMapping.lowercased() }
        let dataVolume = ["/", "system", "volumes", "data"]
        return parts.starts(with: dataVolume) ? ["/"] + parts.dropFirst(dataVolume.count) : parts
    }

    private static let openFlags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC
    private static let keys: Set<URLResourceKey> = [
        .isHiddenKey, .isPackageKey, .isAliasFileKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
    ]

    private static func available(_ url: URL, allowHidden: Bool = false) -> Bool {
        guard let values = try? url.resourceValues(forKeys: keys) else { return false }
        guard allowHidden || values.isHidden != true, values.isPackage != true, values.isAliasFile != true else { return false }
        return values.isUbiquitousItem != true || values.ubiquitousItemDownloadingStatus == .current
            || values.ubiquitousItemDownloadingStatus == .downloaded
    }

    private static func sensitiveName(_ name: String) -> Bool {
        let lower = name.lowercased()
        if lower.hasPrefix(".") || lower.hasSuffix(".icloud") { return true }
        return excludedNames.contains(lower)
    }

    private static let excludedNames: Set<String> = [
        "applications", "system", "private", "network", "volumes", "cores",
        "pictures", "photos", "bilder", "fotos", "music", "musik", "movies", "filme",
        "mail", "messages", "keychains", "passwords", "credentials", "secrets", "passwörter",
        "backups", "backups.backupdb", "time machine", "node_modules", "vendor",
    ]

    private static func hiddenOrDataless(_ info: stat, allowHidden: Bool = false) -> Bool {
        let flags = allowHidden ? SF_DATALESS : SF_DATALESS | UF_HIDDEN
        return info.st_flags & UInt32(flags) != 0
    }

    private static func name(of entry: UnsafeMutablePointer<dirent>) -> String? {
        withUnsafePointer(to: &entry.pointee.d_name) { buffer in
            buffer.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) {
                String(validatingCString: $0)
            }
        }
    }

}
