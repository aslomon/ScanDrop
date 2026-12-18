import Foundation

enum LearnedFiling {
    static let maximumExamples = 512

    static func exampleCount(_ settings: Preferences) -> Int {
        settings.folders.reduce(0) { $0 + ($1.learnedExamples?.count ?? 0) }
    }

    static func match(_ receipt: Receipt, settings: Preferences, firstPage: String) -> Folder? {
        guard settings.learnedFiling == true, receipt.stage == .review,
            receipt.fromInbox == true || receipt.fromScanner == true, receipt.setupCheck != true, receipt.setAside != true,
            receipt.issue == nil, !receipt.suspectedRepeat, receipt.repeatOf == nil, receipt.pages > 0,
            receipt.expected == nil || receipt.expected == receipt.pages,
            exampleCount(settings) <= maximumExamples,
            let page = PagePattern(firstPage)
        else { return nil }

        var winner: Folder?
        for folder in settings.folders {
            let matching = matchingExamples(in: folder, for: page, receiptID: receipt.id)
            guard !matching.isEmpty else { continue }
            // Even one strong example in a different folder makes the destination ambiguous.
            guard winner == nil, matching.count >= 2 else { return nil }
            winner = folder
        }
        return winner
    }

    private static func matchingExamples(in folder: Folder, for page: PagePattern, receiptID: String) -> Set<String> {
        guard let examples = folder.learnedExamples else { return [] }
        return Set(
            examples.compactMap { id, text in
                guard id != receiptID, let example = PagePattern(text), page.matches(example) else { return nil }
                return example.identity
            })
    }

    private struct PagePattern {
        let heading: [String]
        let words: Set<String>
        let identity: String

        init?(_ firstPage: String) {
            let bounded = String(decoding: firstPage.utf8.prefix(4_800), as: UTF8.self).prefix(1_200)
            let lines = bounded.precomposedStringWithCanonicalMapping.lowercased()
                .split(whereSeparator: \.isNewline)
                .map { $0.split { !$0.isLetter && !$0.isNumber }.map(String.init) }
                .filter { !$0.isEmpty }
            guard lines.count >= 5,
                lines.prefix(2).contains(where: { Set($0.filter(Self.isMeaningful)).count >= 2 })
            else { return nil }

            heading = lines.prefix(5).map { $0.joined(separator: " ") }
            words = Set(lines.joined().filter(Self.isMeaningful))
            identity = lines.map { $0.joined(separator: " ") }.joined(separator: "\n")
        }

        func matches(_ example: Self) -> Bool {
            guard heading == example.heading else { return false }
            let shared = words.intersection(example.words).count
            let total = words.count + example.words.count - shared
            return shared >= 8 && shared * 100 >= total * 70
        }

        private static func isMeaningful(_ word: String) -> Bool {
            word.count >= 4 && word.allSatisfy(\.isLetter) && !common.contains(word)
        }

        private static let common: Set<String> = [
            "adresse", "betrag", "datum", "dokument", "firma", "gmbh", "gesamt", "gesamtbetrag", "gutschrift",
            "herr", "frau", "inklusive", "kunde", "kundennummer", "mehrwertsteuer", "menge", "netto", "nummer",
            "rechnung", "rechnungsdatum", "rechnungsnummer", "seite", "steuer", "summe", "zahlung",
            "account", "address", "amount", "customer", "credit", "date", "document", "invoice", "limited",
            "number", "page", "payment", "quantity", "reference", "subtotal", "total",
            "avoir", "client", "contact", "facture", "montant", "nombre", "numéro", "paiement", "société",
        ]
    }
}
