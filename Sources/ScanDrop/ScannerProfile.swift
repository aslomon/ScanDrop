import Foundation
import ScanCore

struct ScannerProfile: Codable, Sendable, Hashable {
    static let ricoh = "Ricoh / Fujitsu"
    static let brands = [ricoh] + ScannerBrands.names + ["Andere"]
    var brand: String
    var model: String
    var alias: String?

    var name: String {
        if let alias, !alias.isEmpty { return alias }
        return product
    }

    var product: String {
        if brand == "Andere" || brand == Self.ricoh || model.localizedCaseInsensitiveContains(brand) { return model }
        return "\(brand) \(model)"
    }

    var isSnap: Bool { brand == Self.ricoh }
    var direct: Bool { isSnap && ScanSnapCatalog.supportsDirect(model) }
    var home: Bool { isSnap && ScanSnapCatalog.supportsHome(model) }

    static func suggested(for device: DiscoveredScanner) -> Self {
        if let model = ScanSnapCatalog.model(in: device.name) {
            return Self(brand: ricoh, model: model)
        }
        let brand = ScannerBrands.brand(for: device.name) ?? "Andere"
        let prefix = brand + " "
        let hasBrand = device.name.lowercased().hasPrefix(prefix.lowercased())
        return Self(brand: brand, model: hasBrand ? String(device.name.dropFirst(prefix.count)) : device.name)
    }

    static func clean(_ name: String) -> String {
        let safe = name.unicodeScalars.prefix(384).filter {
            !CharacterSet.controlCharacters.contains($0) && !$0.properties.isBidiControl
        }
        return String(String.UnicodeScalarView(safe)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension Preferences {
    var savedScanners: [ScannerProfile] {
        var seen = Set<ScannerProfile>()
        let ordered = [scanner].compactMap { $0 } + (scannerChoices ?? [])
        return ordered.filter { seen.insert($0).inserted }
    }
}

extension Desk {
    func selectScanner(_ profile: ScannerProfile) {
        let choices = preferences.savedScanners.filter { $0 != profile }
        guard choices.count < 32 else {
            error = L("Entferne zuerst einen Scanner aus der Liste.")
            return
        }
        change {
            $0.scannerChoices = [profile] + choices
            $0.scanner = profile
        }
    }

    func forgetScanner(_ profile: ScannerProfile) {
        let others = preferences.savedScanners.filter { $0 != profile }
        change {
            $0.scannerChoices = others
            $0.scanner = others.first
        }
    }
}
