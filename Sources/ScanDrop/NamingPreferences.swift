import Foundation
import ScanCore

enum NamingField: String, Codable, Hashable, CaseIterable, Sendable {
    case date, sender, recipient, subject, kind, original

    var title: String {
        switch self {
        case .date: L("Datum")
        case .sender: L("Absender")
        case .recipient: L("Empfänger")
        case .subject: L("Betreff")
        case .kind: L("Dokumentart")
        case .original: L("Originalname")
        }
    }
}

enum NamingKind: String, Codable, CaseIterable, Sendable {
    case general, invoice, contract, letter, receipt, statement

    var title: String {
        switch self {
        case .general: L("Standard")
        case .invoice: L("Rechnung")
        case .contract: L("Vertrag")
        case .letter: L("Brief")
        case .receipt: L("Beleg")
        case .statement: L("Kontoauszug")
        }
    }
}

struct NamingPreferences: Codable, Equatable, Sendable {
    var enabled = false
    var fields: [NamingField] = [.date, .sender, .subject]
    var overrides: [String: [NamingField]] = [:]
    var separator = " – "

    func preview(for kind: NamingKind) -> String {
        let sample: [NamingField: String] = [
            .date: "2026-12-18", .sender: "Nordlicht GmbH", .recipient: "Alex Martin",
            .subject: L("Wartung"), .kind: kind == .general ? NamingKind.invoice.title : kind.title,
            .original: "Scan_042",
        ]
        return proposal(kind: kind, values: sample, sources: [:]).stem + ".pdf"
    }

    func suggest(_ item: Receipt) -> NamingProposal {
        let evidence = NamingEvidence(text: item.namingExcerpt ?? String(item.sample.prefix(1200)), received: item.received)
        var values = evidence.fields
        values[.original] = item.source.deletingPathExtension().lastPathComponent
        return proposal(kind: evidence.kind, values: values, sources: evidence.sources)
    }

    private func proposal(kind: NamingKind, values: [NamingField: String], sources: [NamingField: String]) -> NamingProposal {
        let custom = kind != .general ? overrides[kind.rawValue] : nil
        let order = (custom ?? fields).prefix(NamingField.allCases.count)
        var included = Set<NamingField>()
        let parts = order.compactMap { field -> NamingProposal.Part? in
            guard included.insert(field).inserted else { return nil }
            let value = NamingProposal.clean(values[field] ?? "")
            return NamingProposal.Part(field: field, value: value, source: sources[field].map { String($0.prefix(160)) })
        }
        let joiner = [" – ", " - ", "_", " "].contains(separator) ? separator : " – "
        let components = parts.filter { !$0.value.isEmpty }
        var name = components.map(\.value).joined(separator: joiner)
        let original = NamingProposal.clean(values[.original] ?? "")
        if name.isEmpty {
            name = original
        } else if parts.count > 1, components.count == 1, components.first?.field == .date, !original.isEmpty {
            name += joiner + original
        }
        let stem = NamingProposal.limit(name, bytes: 224)
        return NamingProposal(kind: kind, custom: custom != nil, parts: parts, stem: stem.isEmpty ? "Scan" : stem)
    }
}

struct NamingProposal: Codable, Sendable {
    struct Part: Codable, Sendable {
        let field: NamingField
        let value: String
        let source: String?
    }

    let kind: NamingKind
    let custom: Bool
    let parts: [Part]
    let stem: String

    static func clean(_ input: String) -> String {
        var cleaned = ""
        for scalar in input.precomposedStringWithCanonicalMapping.unicodeScalars.prefix(256) {
            if CharacterSet.controlCharacters.contains(scalar) || scalar.properties.isBidiControl
                || "/\\:*?\"<>|".unicodeScalars.contains(scalar)
            {
                cleaned.append(" ")
            } else {
                cleaned.unicodeScalars.append(scalar)
            }
        }
        let title = cleaned.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let stem = title.lowercased().hasSuffix(".pdf") ? String(title.dropLast(4)) : title
        return limit(stem, bytes: 88)
    }

    static func limit(_ value: String, bytes: Int) -> String {
        var output = ""
        for character in value {
            guard output.utf8.count + character.utf8.count <= bytes else { break }
            output.append(character)
        }
        return output.trimmingCharacters(in: .whitespaces)
    }
}

extension Preferences {
    var names: NamingPreferences { naming ?? NamingPreferences() }
}

extension Receipt {
    func proposedName(_ preferences: Preferences) -> String {
        guard preferences.names.enabled, stage == .review else { return name }
        return preferences.names.suggest(self).stem
    }
}
