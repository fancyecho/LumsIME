import Foundation

/// Lightweight localization helper backed by `zh-Hans.lproj` and `en.lproj`.
enum L10n {
    /// The interface is in Chinese (the system's first language is Chinese), else English.
    static let isChinese = (Locale.preferredLanguages.first ?? "zh-Hans").hasPrefix("zh")

    private static let bundle: Bundle = {
        let lang = isChinese ? "zh-Hans" : "en"
        if let path = Bundle.main.path(forResource: lang, ofType: "lproj"),
           let b = Bundle(path: path) {
            return b
        }
        return .main
    }()

    static func t(_ key: String, fallback: String) -> String {
        bundle.localizedString(forKey: key, value: fallback, table: "Localizable")
    }

    static func f(_ key: String, fallback: String, _ args: CVarArg...) -> String {
        String(format: t(key, fallback: fallback), arguments: args)
    }
}
