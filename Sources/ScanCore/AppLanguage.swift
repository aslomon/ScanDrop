import Foundation

public enum AppLanguage: String, Sendable, CaseIterable {
    case system, german = "de", english = "en", french = "fr", chinese = "zh-Hans"

    public static let preference = "ScanDropLanguage"

    public var name: String {
        switch self {
        case .system: L("Wie macOS")
        case .german: "Deutsch"
        case .english: "English"
        case .french: "Français"
        case .chinese: "简体中文"
        }
    }

    public static var current: Self {
        let selection = Self(rawValue: UserDefaults.standard.string(forKey: preference) ?? "") ?? .system
        if selection != .system { return selection }
        let languages = [german, english, french, chinese].map(\.rawValue)
        let match = Bundle.preferredLocalizations(from: languages).first ?? "de"
        return Self(rawValue: match) ?? .german
    }

    public static var locale: Locale { Locale(identifier: current.rawValue) }

    static var promptName: String {
        switch current {
        case .english: "English"
        case .french: "French"
        case .chinese: "Simplified Chinese"
        default: "German"
        }
    }

    static let bundles: [Self: Bundle] = {
        var result: [Self: Bundle] = [:]
        for language in [english, french, chinese] {
            if let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj") {
                result[language] = Bundle(path: path)
            }
        }
        return result
    }()
}

/// German source strings remain available in command-line builds without app resources.
public func L(_ key: String, _ arguments: CVarArg...) -> String {
    let language = AppLanguage.current
    let format = AppLanguage.bundles[language]?.localizedString(forKey: key, value: key, table: nil) ?? key
    guard !arguments.isEmpty else { return format }
    return String(format: format, arguments: arguments)
}
