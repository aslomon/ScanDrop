import Foundation
import ScanCore

enum ScannerBrands {
    private struct Brand {
        let name: String
        let examples: String
        let support: String
        let guidance: String
        let prefixes: [String]
        let families: NSRegularExpression?

        init(
            _ name: String, examples: String, support: String, guidance: String,
            prefixes: [String] = [], families: String
        ) {
            self.name = name
            self.examples = examples
            self.support = support
            self.guidance = guidance
            self.prefixes = [name.lowercased()] + prefixes
            self.families = try? NSRegularExpression(pattern: families, options: .caseInsensitive)
        }

        func matchesFamily(_ name: String) -> Bool {
            families?.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil
        }

        func matchesPrefix(_ name: String) -> Bool {
            prefixes.contains { prefix in
                guard name.hasPrefix(prefix) else { return false }
                let next = name.dropFirst(prefix.count).first
                return next.map { !$0.isLetter && !$0.isNumber } ?? true
            }
        }
    }

    private static let scanSnap = Brand(
        "Ricoh / Fujitsu", examples: "iX1600, iX2500",
        support: "https://www.pfu.ricoh.com/global/scanners/scansnap/",
        guidance: "Prüfe in ScanSnap Home die Dateiablage für dein Modell.",
        families: #"\b(?:scansnap|ix1600|ix2500)\b"#
    )

    private static let catalog = [
        Brand(
            "Brother", examples: "ADS-1800W, DCP-L2620DW, MFC-L2860DW",
            support: "https://www.brother.de/support",
            guidance:
                "Speichere den Scan in Brother iPrint&Scan als PDF im ScanDrop-Eingang, sofern dein Modell unterstützt wird.",
            families: #"\b(?:ads|dcp|mfc)[ -]?[a-z]?[0-9]{3,4}[a-z0-9]*\b"#
        ),
        Brand(
            "Canon", examples: "imageFORMULA DR-C225 II, CanoScan LiDE 400, PIXMA TS5350i, i-SENSYS MF655Cdw",
            support: "https://www.canon.de/support/",
            guidance:
                "Wähle je nach Modell CaptureOnTouch, IJ Scan Utility Lite oder MF Scan Utility und speichere als PDF im Eingang.",
            families:
                #"\b(?:imageformula|canoscan|lide[ -]?[0-9]+|dr[ -][a-z]?[0-9]{3,4}[a-z]*|(?:pixma[ -]+)?(?:ts|tr|mg)[ -]?[0-9]{4}[a-z]*|pixma[ -]+(?:mp|mx)[ -]?[0-9]{3,4}[a-z]*|(?:i[ -]?sensys[ -]+)?mf[ -]?[0-9]{3,4}[a-z]*)\b"#
        ),
        Brand(
            "Epson", examples: "ES-580W, DS-530 II, Perfection V39 II, ET-2850, ET-3750, WF-4830",
            support: "https://www.epson.de/de_DE/support",
            guidance: "Wähle in Epson ScanSmart oder Epson Scan 2, je nach Modell, PDF und den ScanDrop-Eingang als Speicherort.",
            families:
                #"\b(?:(?:es|ds|ff|rr)[ -][a-z]?[0-9]{2,4}[a-z]*|perfection[ -]+v?[0-9]+|(?:ecotank[ -]+)?et[ -]?(?:27|28|37|38|48|58)[0-9]{2}[a-z]*|(?:workforce[ -]+)?wf[ -]?(?:28|29|38|48|78)[0-9]{2}[a-z]*)\b"#
        ),
        Brand(
            "HP", examples: "ScanJet Pro 3000 s4, OfficeJet Pro 9120e, LaserJet Pro MFP 4102fdw",
            support: "https://support.hp.com/de-de/drivers",
            guidance: "Prüfe beim Modell die passende HP-Scan-App für macOS und speichere die PDF im ScanDrop-Eingang.",
            prefixes: ["hewlett-packard"],
            families:
                #"\b(?:scanjet|officejet[ -]+(?:pro[ -]+)?(?:38|46|52|68|69|80|81|86|87|90|91|97)[0-9]{2}[a-z]*|(?:officejet|laserjet|deskjet|smart tank|envy)\b[^\r\n]{0,40}\b(?:mfp|all[ -]in[ -]one|aio))\b"#
        ),
        Brand(
            "Ricoh fi / SP", examples: "fi-8170, fi-8040, SP-1120N",
            support: "https://www.pfu.ricoh.com/global/scanners/fi/multios-driver/",
            guidance:
                "Prüfe den macOS-Treiber für dein fi- oder SP-Modell. Speichere die PDF in „Digitale Bilder“ im ScanDrop-Eingang.",
            prefixes: ["ricoh", "fujitsu", "pfu"],
            families: #"\b(?:fi[ -]?(?:[0-9]{3,4}[a-z0-9]*|[0-9]{2}f)|sp[ -]?(?:11[0-9]{2}|14[0-9]{2}|22[0-9]{2})[a-z]*)\b"#
        ),
        Brand(
            "Kodak Alaris", examples: "S2050, E1040, ScanMate i940",
            support: "https://www.kodakalaris.com/en/support",
            guidance:
                "Prüfe die Scan-Software für dein Kodak-Modell und exportiere die PDF aus der dort unterstützten Umgebung in den Eingang.",
            prefixes: ["kodak", "alaris"],
            families: #"\b(?:scanmate|(?:kodak(?:[ -]+alaris)?|alaris)[ -]+(?:s[235]|e10|i[1-5])[0-9]{2,3}[a-z]*)\b"#
        ),
        Brand(
            "Kyocera", examples: "ECOSYS MA3500cifx, TASKalfa 2554ci",
            support: "https://www.kyoceradocumentsolutions.de/de/support/downloads.html",
            guidance:
                "Prüfe für dein Modell „Scan to PC“ oder „Scan to SMB“. Verwende als PDF-Ziel den separaten ScanDrop-Eingang.",
            families: #"\b(?:ecosys[ -]+(?:ma|m)[0-9]{4}[a-z]*|taskalfa[ -]+[0-9]{3,4}[a-z]*)\b"#
        ),
        Brand(
            "Xerox", examples: "DocuMate 3460, VersaLink C405, WorkCentre 6515",
            support: "https://www.support.xerox.com/de-de",
            guidance:
                "Prüfe unter „Scan To“ im Xerox-Handbuch die Ziele für dein Modell und speichere die PDF im ScanDrop-Eingang.",
            families:
                #"\b(?:documate|workcentre[ -]+[0-9]{3,4}|versalink[ -]+(?:[bc](?:405|415|505|605|625|70[235]|71[235]|71[02][035]))[a-z]*)\b"#
        ),
        Brand(
            "Lexmark", examples: "MX431adn, CX532adwe",
            support: "https://support.lexmark.com/de_de.html",
            guidance:
                "Suche im Lexmark-Handbuch nach „Scannen an einen Computer“ und speichere den PDF-Export im ScanDrop-Eingang.",
            families: #"\b(?:mx|cx)[ -]?[0-9]{3}[a-z]{2,}\b"#
        ),
        Brand(
            "Samsung", examples: "Xpress SL-M2070, Xpress SL-C480W",
            support: "https://support.hp.com/de-de/drivers/samsung-printers",
            guidance:
                "Prüfe beim HP-Support die Scan-Software für dein Samsung-Modell und speichere die PDF im ScanDrop-Eingang.",
            families: #"\b(?:scx[ -]?[0-9]{3,4}[a-z]*|(?:sl[ -])?(?:m20[78][0-9]|c48[0-9]|c46[0-9])[a-z]*)\b"#
        ),
        Brand(
            "Konica Minolta", examples: "bizhub C250i, bizhub C300i",
            support: "https://www.konicaminolta.de/de-de/support/download-center",
            guidance:
                "Prüfe die Scan-Ziele im bizhub-Handbuch und wähle für eine unterstützte PDF-Übergabe den separaten Eingang.",
            families: #"\bbizhub[ -]+c?[0-9]{3,4}i\b"#
        ),
        Brand(
            "Plustek", examples: "OpticSlim 1180, SmartOffice PS286 Plus",
            support: "https://plustek.com/deu/support/drivers-and-downloads.php",
            guidance:
                "Prüfe, welche Plustek-Software dein Modell unter macOS unterstützt. Speichere daraus als PDF im ScanDrop-Eingang.",
            families: #"\b(?:opticslim|opticpro|opticbook|opticfilm|smartoffice)\b"#
        ),
        Brand(
            "Avision", examples: "AD345FWN, AV332U",
            support: "https://www.avision.com/de/download/",
            guidance:
                "Prüfe den Treiber für dein Avision-Modell und exportiere den Scan aus der unterstützten Scan-Software als PDF in den Eingang.",
            families: #"\b(?:av[ -]?[0-9]{3,4}[a-z]+|ad[ -]?(?:225|33[25]|34[5]|350|370|6090)[a-z]*)\b"#
        ),
        Brand(
            "Panasonic", examples: "KV-S1027C, KV-S1057C",
            support: "https://docs.connect.panasonic.com/pcc/support/scanner/download.html",
            guidance:
                "Prüfe beim Modell „Image Capture Plus“ und das unterstützte Betriebssystem. Lege den PDF-Export im ScanDrop-Eingang ab.",
            families: #"\bkv[ -]s[0-9]{3,4}[a-z]+\b"#
        ),
    ]

    static let names = catalog.map(\.name)

    static func brand(for name: String) -> String? {
        let cleanName = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if scanSnap.matchesFamily(cleanName) { return scanSnap.name }
        return catalog.first { $0.matchesPrefix(cleanName) }?.name
            ?? catalog.first { $0.matchesFamily(cleanName) }?.name
    }

    static func looksLikeScanner(_ name: String) -> Bool {
        if scanSnap.matchesFamily(name) { return true }
        if name.range(
            of: #"\b(?:document|flatbed|sheetfed|film) scanner\b"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil {
            return true
        }
        let cleanName = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let manufacturer = catalog.first(where: { $0.matchesPrefix(cleanName) }) {
            return manufacturer.matchesFamily(cleanName)
        }
        return catalog.contains { $0.matchesFamily(cleanName) }
    }

    static func examples(for brand: String) -> [String] {
        guard let entry = entry(for: brand) else { return [] }
        return entry.examples.components(separatedBy: ", ")
    }

    static func supportURL(for brand: String) -> URL? {
        entry(for: brand).flatMap { URL(string: $0.support) }
    }

    static func guidance(for brand: String) -> String {
        if let entry = entry(for: brand) { return L(entry.guidance) }
        return L("Speichere den Scan mit der passenden Scan-Software als PDF im ScanDrop-Eingang.")
    }

    private static func entry(for brand: String) -> Brand? {
        brand == scanSnap.name ? scanSnap : catalog.first { $0.name == brand }
    }
}
