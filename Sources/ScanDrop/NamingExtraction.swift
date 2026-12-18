import Foundation

enum NamingDocumentDate {
    static func parse(_ text: String) -> String? {
        if let match = text.wholeMatch(of: /([0-9]{4})-([0-9]{1,2})-([0-9]{1,2})/) {
            return validated(year: Int(match.1), month: Int(match.2), day: Int(match.3))
        }
        if let match = text.wholeMatch(of: /([0-9]{4})年([0-9]{1,2})月([0-9]{1,2})日/) {
            return validated(year: Int(match.1), month: Int(match.2), day: Int(match.3))
        }
        if let match = text.wholeMatch(of: /([0-9]{1,2})[.]([0-9]{1,2})[.]([0-9]{4})/) {
            return validated(year: Int(match.3), month: Int(match.2), day: Int(match.1))
        }
        if let match = text.wholeMatch(of: /([0-9]{1,2})\/([0-9]{1,2})\/([0-9]{4})/),
            let first = Int(match.1), let second = Int(match.2)
        {
            if first > 12 || first == second { return validated(year: Int(match.3), month: second, day: first) }
            if second > 12 { return validated(year: Int(match.3), month: first, day: second) }
            return nil
        }
        return parseNamedMonth(text)
    }

    static func isoDate(_ date: Date) -> String? {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return validated(year: parts.year, month: parts.month, day: parts.day)
    }

    private static func parseNamedMonth(_ text: String) -> String? {
        let parts = text.lowercased().split(whereSeparator: \.isWhitespace)
        guard parts.count == 3, parts[2].count == 4, let year = Int(parts[2]) else { return nil }
        let punctuation = CharacterSet(charactersIn: ".,")
        let first = parts[0].trimmingCharacters(in: punctuation)
        let second = parts[1].trimmingCharacters(in: punctuation)
        if let day = Int(first) {
            return validated(year: year, month: months[second], day: day)
        }
        return validated(year: year, month: months[first], day: Int(second))
    }

    private static func validated(year: Int?, month: Int?, day: Int?) -> String? {
        guard let year, let month, let day, (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day)
        else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: components),
            calendar.dateComponents([.year, .month, .day], from: date) == components
        else { return nil }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    private static let months: [String: Int] = [
        "januar": 1, "january": 1, "janvier": 1, "jan": 1, "janv": 1,
        "februar": 2, "february": 2, "février": 2, "feb": 2, "févr": 2,
        "märz": 3, "maerz": 3, "march": 3, "mars": 3, "mar": 3, "mär": 3,
        "april": 4, "avril": 4, "apr": 4, "avr": 4,
        "mai": 5, "may": 5,
        "juni": 6, "june": 6, "juin": 6, "jun": 6,
        "juli": 7, "july": 7, "juillet": 7, "jul": 7, "juil": 7,
        "august": 8, "août": 8, "aug": 8,
        "september": 9, "septembre": 9, "sep": 9, "sept": 9,
        "oktober": 10, "october": 10, "octobre": 10, "okt": 10, "oct": 10,
        "november": 11, "novembre": 11, "nov": 11,
        "dezember": 12, "december": 12, "décembre": 12, "dez": 12, "dec": 12, "déc": 12,
    ]
}
