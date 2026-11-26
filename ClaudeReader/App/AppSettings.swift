import Foundation
import Observation

enum AppLanguage: String, CaseIterable, Identifiable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    var id: String { rawValue }

    /// Always shown in its own language, so users can find it either way.
    var nativeName: String {
        switch self {
        case .english: "English"
        case .simplifiedChinese: "简体中文"
        }
    }

    var locale: Locale { Locale(identifier: rawValue) }
}

/// User preferences. The interface language defaults to English and can be
/// switched to Simplified Chinese in Settings; views update immediately.
@Observable
final class AppSettings {
    static let shared = AppSettings()

    private static let languageKey = "appLanguage"

    var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.languageKey)
            L10n.current = language
        }
    }

    private init() {
        let stored = UserDefaults.standard.string(forKey: Self.languageKey)
        let language = stored.flatMap(AppLanguage.init(rawValue:)) ?? .english
        self.language = language
        L10n.current = language
    }

    /// Localized string for the current language. Reading `language` here makes
    /// SwiftUI views that call it re-render when the language changes.
    func t(_ key: String) -> String {
        L10n.string(key, language: language)
    }

    func t(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: L10n.string(key, language: language), locale: language.locale, arguments: arguments)
    }
}

/// Looks strings up in the `.lproj` bundle of the chosen language rather than
/// the system language, which lets the app switch languages at runtime.
enum L10n {
    nonisolated(unsafe) static var current: AppLanguage = .english

    nonisolated static func string(_ key: String, language: AppLanguage? = nil) -> String {
        let language = language ?? current
        if let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            let value = bundle.localizedString(forKey: key, value: nil, table: nil)
            if value != key { return value }
        }
        // Fall back to English, then to the key itself.
        if language != .english { return string(key, language: .english) }
        return key
    }
}
