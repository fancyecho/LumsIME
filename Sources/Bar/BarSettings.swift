import Foundation

/// 光效: light played on the glass, chosen in the input menu or Preferences.
enum LumaGlow: String, CaseIterable, Identifiable {
    case off, soft, flow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return L10n.t("glow.off", fallback: "无")
        case .soft: return L10n.t("glow.soft", fallback: "柔光")
        case .flow: return L10n.t("glow.flow", fallback: "流光")
        }
    }
}

/// What there is to choose about the candidate bar.
extension LumaSettings {
    /// 光效. (Kept under the key of 磨砂, the one skin since 晶透 was retired; before skins it was "glow".)
    static var glow: LumaGlow {
        get {
            if let arg = argument("--glow"), let glow = LumaGlow(rawValue: arg) { return glow }
            let defaults = UserDefaults.standard
            return (defaults.string(forKey: "glow.frost") ?? defaults.string(forKey: "glow")).flatMap(LumaGlow.init) ?? .off
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "glow.frost") }
    }

    /// Candidate orientation: horizontal row (default) or vertical card.
    static var layout: LumaLayout {
        get {
            if let arg = argument("--layout"), let layout = LumaLayout(rawValue: arg) { return layout }
            return UserDefaults.standard.string(forKey: "layout").flatMap(LumaLayout.init) ?? .horizontal
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "layout")
            sessionsNeedUpdate()
        }
    }

    /// The panel's glass. `--glass frosted|sunrise|liquid` overrides it (for screenshots).
    static var glass: LumaGlass {
        get {
            if let arg = argument("--glass"), let glass = LumaGlass(rawValue: arg) { return glass }
            return UserDefaults.standard.string(forKey: "glass").flatMap(LumaGlass.init) ?? .frosted
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "glass") }
    }

    /// 日出's light: the time of day's, unless one is kept. `--hour dawn|day|dusk|night` overrides it.
    static var hour: LumaHour {
        get {
            if let arg = argument("--hour"), let hour = LumaHour(rawValue: arg) { return hour }
            return UserDefaults.standard.string(forKey: "hour").flatMap(LumaHour.init) ?? .auto
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "hour") }
    }

    /// 候选字号. `--size small|regular|large|huge` overrides it (for screenshots).
    static var textSize: LumaTextSize {
        get {
            if let arg = argument("--size"), let size = LumaTextSize(rawValue: arg) { return size }
            return UserDefaults.standard.string(forKey: "textSize").flatMap(LumaTextSize.init) ?? .regular
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "textSize") }
    }

    /// The pinyin line above the candidates. Off by default: the text field already shows it.
    static var showPinyin: Bool {
        get {
            if CommandLine.arguments.contains("--pinyin") { return true }
            return UserDefaults.standard.object(forKey: "showPinyin") as? Bool ?? false
        }
        set { UserDefaults.standard.set(newValue, forKey: "showPinyin") }
    }
}
