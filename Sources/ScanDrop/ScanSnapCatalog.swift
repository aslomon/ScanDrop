import Foundation

enum ScanSnapCatalog {
    private static let direct = ["iX2500", "iX2500 Receipt Edition", "iX1600", "iX1600 Receipt Edition"]
    private static let home = direct + ["iX2400", "iX1400", "iX1300", "iX110", "iX100", "SV600", "S1300i"]
    private static let tahoeHome = ["iX1500", "S1100i", "S1100"]
    private static let older = [
        "iX500", "iX500 Sansan Edition", "Evernote Edition", "N1800",
        "S1500", "S1500M", "S1300", "S510", "S510M", "S500", "S500M", "S300", "S300M",
        "fi-5110EOX3", "fi-5110EOX2", "fi-5110EOXM", "fi-5110EOX",
        "fi-4110EOX3", "fi-4110EOX2", "fi-4110EOX", "fi-4010SSF2", "fi-4010SSF",
    ]
    private static let identifiers = home + tahoeHome + older
    static let models: [String] = identifiers.map { "ScanSnap \($0)" }

    private static let names = Dictionary(uniqueKeysWithValues: zip(identifiers.map { $0.lowercased() }, models))
    private static let aliases = [
        "ix2500re": "ix2500 receipt edition",
        "ix1600re": "ix1600 receipt edition",
        "fi-ix500en": "evernote edition",
        "fi-ix500se": "ix500 sansan edition",
        "ix500 evernote edition": "evernote edition",
        "sansan edition": "ix500 sansan edition",
        "ix500 deluxe": "ix500",
        "s1300i deluxe": "s1300i",
        "s1100 deluxe": "s1100",
    ]

    static func model(in name: String) -> String? {
        guard name.utf8.prefix(129).count <= 128,
            name.utf8.allSatisfy({ (32...126).contains($0) })
        else { return nil }

        var words = name.lowercased().split(separator: " ")[...]
        if let brand = words.first, ["ricoh", "fujitsu", "pfu"].contains(brand) {
            words = words.dropFirst()
        }
        if words.first == "scansnap" { words = words.dropFirst() }
        let label = words.joined(separator: " ")
        if let model = canonicalName(label) { return model }

        for suffix in [" (black)", " (white)", " black", " white", " scanner"] where label.hasSuffix(suffix) {
            if let model = canonicalName(String(label.dropLast(suffix.count))) { return model }
        }

        guard let separator = label.lastIndex(of: "-") else { return nil }
        let suffix = label[label.index(after: separator)...]
        guard !suffix.isEmpty,
            suffix.utf8.allSatisfy({ (48...57).contains($0) || (97...122).contains($0) })
        else { return nil }
        return canonicalName(String(label[..<separator]))
    }

    static func supportsDirect(_ model: String) -> Bool {
        direct.contains { "ScanSnap \($0)" == model }
    }

    static func supportsHome(_ model: String) -> Bool {
        if home.contains(where: { "ScanSnap \($0)" == model }) { return true }
        return ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26
            && tahoeHome.contains { "ScanSnap \($0)" == model }
    }

    private static func canonicalName(_ label: String) -> String? {
        names[aliases[label] ?? label]
    }
}
