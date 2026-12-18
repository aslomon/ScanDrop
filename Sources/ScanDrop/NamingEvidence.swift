import Foundation
import ScanCore

struct NamingEvidence: Sendable {
    let fields: [NamingField: String]
    let sources: [NamingField: String]
    let kind: NamingKind

    init(text: String, received: Date) {
        let evidence = Self.extract(Self.boundedLines(text))
        let recognizedKind = Self.unique(evidence.kinds)
        kind = recognizedKind?.value ?? .general
        var fields: [NamingField: String] = [:]
        var sources: [NamingField: String] = [:]
        for (field, entries) in evidence.fields {
            guard let entry = Self.unique(entries) else { continue }
            fields[field] = entry.value
            sources[field] = entry.source
        }
        if fields[.date] == nil {
            fields[.date] = NamingDocumentDate.isoDate(received)
            sources[.date] = L("Eingangsdatum des Scans")
        }
        if let entry = recognizedKind {
            fields[.kind] = entry.value.title
            sources[.kind] = entry.source
        }
        self.fields = fields
        self.sources = sources
    }

    private struct Entry<Value> {
        let value: Value
        let source: String
    }

    private static func boundedLines(_ text: String) -> [String] {
        let bytes = text.utf8.prefix(4_097)
        let prefix = String(decoding: bytes.prefix(4_096), as: UTF8.self)
        let complete: Substring
        if bytes.count > 4_096 {
            guard let lastBreak = prefix.lastIndex(where: \.isNewline) else { return [] }
            complete = prefix[..<lastBreak]
        } else {
            complete = prefix[...]
        }
        return complete.split(whereSeparator: \.isNewline).prefix(48)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func extract(_ lines: [String]) -> (fields: [NamingField: [Entry<String>]], kinds: [Entry<NamingKind>]) {
        var fields: [NamingField: [Entry<String>]] = [:]
        var kinds: [Entry<NamingKind>] = []
        for (index, line) in lines.enumerated() {
            guard !line.isEmpty, line.count <= 112,
                !line.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            else { continue }
            if let pair = labelledValue(line) {
                if kindLabels.contains(pair.label), let kind = documentKind(pair.value) {
                    kinds.append(Entry(value: kind, source: line))
                } else if let field = fieldLabels[pair.label], let value = evidenceValue(pair.value, for: field) {
                    fields[field, default: []].append(Entry(value: value, source: line))
                }
            } else if let date = inlineDate(line) {
                fields[.date, default: []].append(Entry(value: date, source: line))
            } else if index < 8, let kind = documentKind(line) {
                kinds.append(Entry(value: kind, source: line))
            }
        }
        return (fields, kinds)
    }

    private static func unique<Value: Equatable>(_ entries: [Entry<Value>]) -> Entry<Value>? {
        guard let first = entries.first, entries.allSatisfy({ $0.value == first.value }) else { return nil }
        return first
    }

    private static func labelledValue(_ line: String) -> (label: String, value: String)? {
        guard let separator = line.firstIndex(where: { $0 == ":" || $0 == "：" }) else { return nil }
        let label = normalized(line[..<separator].trimmingCharacters(in: .whitespaces))
        let value = line[line.index(after: separator)...].trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty, !value.isEmpty else { return nil }
        return (label, value)
    }

    private static func evidenceValue(_ value: String, for field: NamingField) -> String? {
        if field == .date { return NamingDocumentDate.parse(value) }
        guard value.count <= 80, value.contains(where: \.isLetter), !placeholders.contains(normalized(value))
        else { return nil }
        return value
    }

    private static func inlineDate(_ line: String) -> String? {
        let text = normalized(line)
        return dateLabels.lazy.compactMap { label in
            let prefix = label + " "
            guard text.hasPrefix(prefix) else { return nil }
            return NamingDocumentDate.parse(String(text.dropFirst(prefix.count)))
        }.first
    }

    private static func documentKind(_ line: String) -> NamingKind? {
        let heading = normalized(line)
        if let kind = headings[heading] { return kind }
        // A numbered invoice heading may include its reference, but never surrounding prose.
        if heading.wholeMatch(of: /(?:rechnung|invoice|facture) +(n[°o.]? *|nr[.]? *|# *)?[0-9][a-z0-9-]{0,20}/) != nil {
            return .invoice
        }
        return nil
    }

    private static func normalized(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static let placeholders: Set<String> = [
        "unbekannt", "nicht angegeben", "unknown", "not specified", "n/a", "non renseigné", "未知", "未注明",
    ]

    private static let kindLabels: Set<String> = ["dokumentart", "dokumenttyp", "document type", "type de document", "文档类型"]

    private static let fieldLabels: [String: NamingField] = [
        "datum": .date, "dokumentdatum": .date, "rechnungsdatum": .date, "ausstellungsdatum": .date,
        "briefdatum": .date, "vertragsdatum": .date, "belegdatum": .date,
        "date": .date, "document date": .date, "invoice date": .date, "issue date": .date, "date of issue": .date,
        "date du document": .date, "date de facture": .date, "date de la facture": .date, "date d'émission": .date,
        "日期": .date, "文档日期": .date, "开票日期": .date, "签发日期": .date,
        "absender": .sender, "rechnungssteller": .sender, "aussteller": .sender, "von": .sender,
        "sender": .sender, "issuer": .sender, "from": .sender,
        "expéditeur": .sender, "émetteur": .sender, "发件人": .sender, "开票方": .sender, "销售方": .sender,
        "empfänger": .recipient, "rechnungsempfänger": .recipient, "an": .recipient,
        "recipient": .recipient, "bill to": .recipient, "to": .recipient,
        "destinataire": .recipient, "收件人": .recipient, "接收方": .recipient, "购买方": .recipient,
        "betreff": .subject, "thema": .subject, "subject": .subject, "objet": .subject, "主题": .subject, "事由": .subject,
    ]

    private static let dateLabels = fieldLabels.compactMap { label, field in field == .date ? label : nil }

    private static let headings: [String: NamingKind] = [
        "rechnung": .invoice, "invoice": .invoice, "facture": .invoice, "发票": .invoice,
        "steuerrechnung": .invoice, "tax invoice": .invoice, "增值税发票": .invoice,
        "vertrag": .contract, "mietvertrag": .contract, "arbeitsvertrag": .contract,
        "contract": .contract, "employment contract": .contract, "lease agreement": .contract,
        "contrat": .contract, "contrat de travail": .contract, "contrat de location": .contract,
        "合同": .contract, "劳动合同": .contract, "租赁合同": .contract,
        "brief": .letter, "anschreiben": .letter, "letter": .letter, "lettre": .letter, "信函": .letter,
        "quittung": .receipt, "kassenbon": .receipt, "receipt": .receipt,
        "reçu": .receipt, "ticket de caisse": .receipt, "收据": .receipt,
        "abrechnung": .statement, "jahresabrechnung": .statement, "kontoauszug": .statement,
        "statement": .statement, "bank statement": .statement, "account statement": .statement,
        "relevé de compte": .statement, "décompte": .statement, "对账单": .statement, "银行对账单": .statement,
    ]
}
