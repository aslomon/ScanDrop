import Foundation
import ScanCore

struct FilingRule: Identifiable, Codable, Equatable, Sendable {
    var id = UUID().uuidString
    var folderID: String
    var issuer: String
    var documentType: String

    static func resolve(_ receipt: Receipt, settings: Preferences) -> Folder? {
        resolve(receipt, settings: settings, pages: [receipt.sample])
    }

    static func resolve(_ receipt: Receipt, settings: Preferences, pages: [String]) -> Folder? {
        guard receipt.stage == .review, receipt.issue == nil, !receipt.suspectedRepeat,
            receipt.expected == nil || receipt.expected == receipt.pages,
            settings.automaticRules?.isEmpty == false,
            let firstPage = pages.first
        else { return nil }
        let destinations = Set(matchingRules(first: firstPage, settings: settings).map(\.folderID))
        guard destinations.count == 1, let destination = destinations.first else { return nil }
        return settings.folders.first { $0.id == destination }
    }

    static func matchingRules(first: String, settings: Preferences) -> [Self] {
        let text = normalize(first)
        let eligible = Set(settings.folders.map(\.id))
        return (settings.automaticRules ?? []).filter {
            eligible.contains($0.folderID) && $0.matcher?.matches(text) == true
        }
    }

    fileprivate var matcher: FilingRuleMatcher? {
        FilingRuleMatcher(issuer: Self.normalize(issuer), documentType: Self.normalize(documentType))
    }

    var validationMessage: String? {
        let phrases = [Self.normalize(issuer), Self.normalize(documentType)]
        guard phrases.allSatisfy({ !$0.isEmpty }) else { return L("Trage Absender und Dokumentart ein.") }
        guard phrases.allSatisfy(FilingRuleMatcher.isValid) else {
            return L("Jede Textstelle braucht 2 bis 120 Zeichen und mindestens einen Buchstaben.")
        }
        guard matcher != nil else { return L("Wähle zwei unabhängige Textstellen, die einander nicht enthalten.") }
        return nil
    }

    func hasSamePhrases(as other: Self) -> Bool {
        let phrases = Set([Self.normalize(issuer), Self.normalize(documentType)])
        return phrases == Set([Self.normalize(other.issuer), Self.normalize(other.documentType)])
    }

    fileprivate static func normalize(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.lowercased()
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

private struct FilingRuleMatcher {
    let issuer: NSRegularExpression
    let documentType: NSRegularExpression

    init?(issuer: String, documentType: String) {
        guard let issuerPattern = Self.pattern(for: issuer),
            let typePattern = Self.pattern(for: documentType),
            !Self.matches(issuerPattern, in: documentType),
            !Self.matches(typePattern, in: issuer)
        else { return nil }
        self.issuer = issuerPattern
        self.documentType = typePattern
    }

    func matches(_ text: String) -> Bool {
        Self.matches(issuer, in: text) && Self.matches(documentType, in: text)
    }

    static func isValid(_ phrase: String) -> Bool {
        (2...120).contains(phrase.count) && phrase.contains(where: \.isLetter)
    }

    private static func pattern(for phrase: String) -> NSRegularExpression? {
        guard isValid(phrase) else { return nil }
        let literal = NSRegularExpression.escapedPattern(for: phrase)
        let word = #"[\p{L}\p{M}\p{N}\p{Pc}]"#
        return try? NSRegularExpression(pattern: "(?<!\(word))\(literal)(?!\(word))")
    }

    private static func matches(_ pattern: NSRegularExpression, in text: String) -> Bool {
        pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}

struct FilingRulePreview: Sendable {
    let rule: FilingRule
    let documents: [String]
    static func snapshot(_ receipts: [Receipt]) -> [String] {
        receipts.filter { $0.stage == .review || $0.stage == .filed }.map {
            [$0.id, $0.stage.rawValue, $0.folderID ?? "", $0.derivativeHash ?? ""].joined(separator: "/")
        }
    }

    static func evaluate(_ draft: FilingRule, receipts: [Receipt], store: Library) throws -> Self {
        guard let matcher = draft.matcher else { throw Problem(L("Bitte Regel prüfen.")) }
        var result = Self(rule: draft, documents: snapshot(receipts))
        for item in receipts where item.stage == .review || item.stage == .filed {
            guard let page = try store.pages(item.id).first else { throw Problem(L("Erste Seite fehlt.")) }
            guard matcher.matches(FilingRule.normalize(page)) else { continue }
            result.count += 1
            if result.examples.count < 3 { result.examples.append(item) }
            if item.stage == .filed, let folderID = item.folderID, folderID != draft.folderID {
                result.hasConflict = true
            }
        }
        return result
    }
    var count = 0
    var examples: [Receipt] = []
    var hasConflict = false
}
