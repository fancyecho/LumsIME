import Foundation

/// How the word being typed is shown: in the candidate bar, or in the page's own line.
enum LumaStyle: String, CaseIterable, Identifiable {
    case bar, inline

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bar: return L10n.t("style.bar", fallback: "候选栏")
        case .inline: return L10n.t("style.inline", fallback: "描红")
        }
    }
}

enum LumaSettings {
    /// Posted when a setting that Rime sessions carry changes (typo correction, emoji, layout,
    /// punctuation), so each engine applies it before its next key instead of checking
    /// every keystroke.
    static let didChangeNotification = Notification.Name("LumaSettingsDidChange")

    static func sessionsNeedUpdate() {
        NotificationCenter.default.post(name: didChangeNotification, object: nil)
    }

    /// The candidate bar, unless the user has asked for 描红. `--style bar|inline` overrides it (for tests).
    static var style: LumaStyle {
        get {
            if let arg = argument("--style"), let style = LumaStyle(rawValue: arg) { return style }
            return UserDefaults.standard.string(forKey: "style").flatMap(LumaStyle.init) ?? .bar
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "style")
            sessionsNeedUpdate()
        }
    }

    /// Emoji among the candidates (rime-ice's emoji switch). Off by default.
    static var emoji: Bool {
        get { UserDefaults.standard.object(forKey: "emoji") as? Bool ?? false }
        set {
            UserDefaults.standard.set(newValue, forKey: "emoji")
            sessionsNeedUpdate()
        }
    }

    /// Smart typo correction (see Support/rime/lua/luma_typo.lua).
    static var typoCorrection: Bool {
        get { UserDefaults.standard.object(forKey: "typoCorrection") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "typoCorrection")
            sessionsNeedUpdate()
        }
    }

    /// Chinese punctuation in Chinese mode (off: ASCII punctuation, rime-ice's ascii_punct).
    static var chinesePunctuation: Bool {
        get { UserDefaults.standard.object(forKey: "chinesePunctuation") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "chinesePunctuation")
            sessionsNeedUpdate()
        }
    }

    /// Apps whose text fields start out in English (like Squirrel's app_options ascii_mode).
    /// Empty by default.
    static var englishApps: [String] {
        get { UserDefaults.standard.stringArray(forKey: "englishApps") ?? [] }
        set {
            let unique = Array(NSOrderedSet(array: newValue.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty })) as? [String] ?? []
            UserDefaults.standard.set(unique, forKey: "englishApps")
        }
    }

    /// Briefly show 中 / A when moving into a text field whose mode differs from the last one seen.
    static var showModeOnFocus: Bool {
        get { UserDefaults.standard.object(forKey: "showModeOnFocus") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "showModeOnFocus") }
    }

    /// The grammar model (see GrammarModel): downloaded when on, removed when switched off. Until
    /// the user has chosen (see GrammarOffer), it's on only where it's already there or on its way.
    static var grammarModel: Bool {
        get {
            if CommandLine.arguments.contains("--fetch-model") { return true }
            return UserDefaults.standard.object(forKey: "grammarModel") as? Bool ?? GrammarModel.underWay
        }
        set { UserDefaults.standard.set(newValue, forKey: "grammarModel") }
    }

    static var grammarModelChosen: Bool { UserDefaults.standard.object(forKey: "grammarModel") != nil }

    /// Learn which word usually follows which (see HabitMemory).
    static var learnHabits: Bool {
        get { UserDefaults.standard.object(forKey: "learnHabits") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "learnHabits") }
    }

    static var autoCheckUpdates: Bool {
        get { UserDefaults.standard.object(forKey: "autoCheckUpdates") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoCheckUpdates") }
    }

    static var lastUpdateCheck: Date? {
        get { UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "lastUpdateCheck") }
    }

    static var skippedVersion: String? {
        get { UserDefaults.standard.string(forKey: "skippedVersion") }
        set { UserDefaults.standard.set(newValue, forKey: "skippedVersion") }
    }

    /// Opt-in key log for diagnosing input problems (`defaults write
    /// io.github.fancyecho.inputmethod.Luma debugKeys -bool true`). It records keystrokes, so it
    /// is off by default and only meant to be switched on briefly.
    static var debugging: Bool { UserDefaults.standard.bool(forKey: "debugKeys") }

    static func debugLog(_ line: @autoclosure () -> String) {
        guard debugging else { return }
        let url = URL(fileURLWithPath: LumaPaths.user + "/keys.log")
        let entry = Data((ISO8601DateFormatter().string(from: Date()) + " " + line() + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(entry); try? h.close()
        } else {
            FileManager.default.createFile(atPath: url.path, contents: entry, attributes: [.posixPermissions: 0o600])
        }
    }

    static func argument(_ name: String) -> String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}
