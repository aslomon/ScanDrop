import Foundation

// Similarity is a warning, never authorisation to merge, overwrite or discard.
struct ScanTextSample {
    private let pairs: Set<String>
    private static let minimumPairs = 30

    init(_ text: String) {
        let words = text.prefix(2400).lowercased().split { !$0.isLetter && !$0.isNumber }
        pairs = Set(zip(words, words.dropFirst()).map { "\($0) \($1)" })
    }

    private func resembles(_ other: Self) -> Bool {
        guard other.pairs.count >= Self.minimumPairs else { return false }
        let shared = pairs.intersection(other.pairs).count
        let total = pairs.count + other.pairs.count - shared
        return shared * 100 >= total * 78
    }

    static func match(_ item: Receipt, among items: [Receipt]) -> String? {
        guard item.stage == .review, item.sameTextAs == nil, item.duplicate == nil else { return nil }
        let sample = Self(item.sample)
        guard sample.pairs.count >= minimumPairs else { return nil }
        for earlier in items.lazy.filter({ $0.received < item.received && $0.pages == item.pages && $0.id != item.id }).prefix(
            512)
        {
            if sample.resembles(Self(earlier.sample)) { return earlier.name }
        }
        return nil
    }
}
