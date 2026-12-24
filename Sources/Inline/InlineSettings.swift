import Foundation

/// 描红's ink before the word is written.
enum LumaInk: String, CaseIterable, Identifiable {
    case red, blue

    var id: String { rawValue }

    var title: String {
        switch self {
        case .red: return L10n.t("ink.red", fallback: "朱")
        case .blue: return L10n.t("ink.blue", fallback: "蓝")
        }
    }

    @MainActor var hue: PageLayers.Hue { self == .red ? .red : .blue }
}

/// What there is to choose about 描红.
extension LumaSettings {
    static var ink: LumaInk {
        get {
            if let arg = argument("--ink"), let ink = LumaInk(rawValue: arg) { return ink }
            return UserDefaults.standard.string(forKey: "ink").flatMap(LumaInk.init) ?? .red
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "ink") }
    }

    /// Opt-in log of what fields answer when asked where the composed text is (`defaults write
    /// io.github.fancyecho.inputmethod.Luma debugInline -bool true`): numbers only, never any text.
    static var tracing: Bool { UserDefaults.standard.bool(forKey: "debugInline") }

    static func trace(_ line: @autoclosure () -> String) {
        guard tracing else { return }
        let url = URL(fileURLWithPath: LumaPaths.user + "/inline.log")
        let entry = Data(String(format: "%.4f %@\n", ProcessInfo.processInfo.systemUptime, line()).utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(entry); try? h.close()
        } else {
            FileManager.default.createFile(atPath: url.path, contents: entry, attributes: [.posixPermissions: 0o600])
        }
    }
}

extension LumaInk {
    /// What the word is called while it's in this ink, and what's in the other one.
    var word: String { self == .red ? L10n.t("ink.red.word", fallback: "红字") : L10n.t("ink.blue.word", fallback: "蓝字") }
    var models: String { self == .red ? L10n.t("ink.blue.colour", fallback: "蓝色") : L10n.t("ink.red.colour", fallback: "红色") }
}
