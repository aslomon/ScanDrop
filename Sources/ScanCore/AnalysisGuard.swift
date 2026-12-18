import Foundation

/// Reject a few high-impact changes of meaning even when the cited line is genuine.
enum AnalysisGuard {
    private static let estimates: Set<String> = [
        "angebot", "kostenvoranschlag", "devis", "estimate", "quotation", "quote",
    ]
    private static let invoiceTerms = ["rechnung", "invoice", "facture", "发票", "账单"]

    static func fallback(source: String, title: String, summary: String, page: Int) -> Analysis? {
        let terms = source.lowercased().split { !$0.isLetter }.map(String.init)
        let generated = (title + " " + summary).lowercased()
        let estimate = !estimates.isDisjoint(with: terms) || source.contains("报价")
        let mislabeled = estimate && !isInvoice(source.lowercased()) && isInvoice(generated)
        let numbers = Set(source.split { !$0.isNumber })
        let invented = generated.split { !$0.isNumber }.contains { $0.count >= 2 && !numbers.contains($0) }
        guard mislabeled || invented else { return nil }
        let lines = source.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let heading = lines.first { line in
            let words = line.lowercased().split { !$0.isLetter }.map(String.init)
            return !estimates.isDisjoint(with: words) || line.contains("报价")
        }
        let safeTitle = String((heading ?? lines.first ?? "").prefix(100))
        return Analysis(summary: String(source.prefix(900)), title: safeTitle, facts: [], evidencePage: page, quotedOnly: true)
    }

    private static func isInvoice(_ text: String) -> Bool {
        invoiceTerms.contains(where: text.contains)
    }
}
