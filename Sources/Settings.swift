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

enum LumaSettings {
    /// Posted when a setting that Rime sessions carry changes (typo correction, emoji, layout,
    /// punctuation), so each engine applies it before its next key instead of checking
    /// every keystroke.
    static let didChangeNotification = Notification.Name("LumaSettingsDidChange")

    private static func sessionsNeedUpdate() {
        NotificationCenter.default.post(name: didChangeNotification, object: nil)
    }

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

    static var ink: LumaInk {
        get {
            if let arg = argument("--ink"), let ink = LumaInk(rawValue: arg) { return ink }
            return UserDefaults.standard.string(forKey: "ink").flatMap(LumaInk.init) ?? .red
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "ink") }
    }

    /// The panel's glass. `--glass liquid|frosted` overrides it (for screenshots).
    static var glass: LumaGlass {
        get {
            if let arg = argument("--glass"), let glass = LumaGlass(rawValue: arg) { return glass }
            return UserDefaults.standard.string(forKey: "glass").flatMap(LumaGlass.init) ?? .frosted
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "glass") }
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

    static func argument(_ name: String) -> String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}

/// The small reading line above the candidates: tone-marked pinyin for the highlighted
/// candidate, followed by the raw syllables it doesn't cover yet. Syllables a typo correction
/// changed are flagged so the panel can tint them.
struct PinyinHeader: Equatable {
    struct Syllable: Equatable {
        var text: String
        var corrected = false
    }

    var lead: [Syllable] = []
    var rest = ""

    static func make(preedit: String, candidate: String, corrected: String? = nil) -> PinyinHeader {
        // Rime shows already-selected segments as Hanzi at the front; keep only the raw syllables.
        // When a shorter candidate is highlighted, Rime leaves the uncovered tail as one chunk
        // ("qizhenhao"), so re-split every chunk into syllables.
        let raw = preedit
            .split(whereSeparator: { $0 == " " || $0 == "'" })
            .map(String.init)
            .filter { $0.unicodeScalars.allSatisfy { $0.isASCII || $0 == "ü" } }
            .flatMap(Syllables.split)

        let hanzi = candidate.unicodeScalars.filter { $0.properties.isIdeographic }
        guard !hanzi.isEmpty, hanzi.count == candidate.unicodeScalars.count else {
            return PinyinHeader(rest: raw.joined(separator: " "))
        }

        // For a correction, what the word really reads takes the place of what was typed.
        let intended = corrected?.split(separator: " ").map(String.init)
        let toned = tonedSyllables(candidate)
        var lead: [Syllable] = []
        for (i, syllable) in toned.enumerated() {
            let typed = i < raw.count ? raw[i] : nil
            let reading = intended.flatMap { i < $0.count ? $0[i] : nil } ?? typed
            var fixed = false
            if let typed, let intended, i < intended.count {
                let a = plain(intended[i]), b = plain(typed)
                fixed = !(a == b || (i == raw.count - 1 && a.hasPrefix(b)))
            }
            let text: String
            if let reading, !plain(syllable).hasPrefix(plain(reading)) {
                text = reading  // polyphone the transform got wrong; trust the reading
            } else {
                text = syllable
            }
            lead.append(Syllable(text: text, corrected: fixed))
        }
        let rest = raw.count > toned.count ? raw[toned.count...].joined(separator: " ") : ""
        return PinyinHeader(lead: lead, rest: rest)
    }

    private static let cacheLock = NSLock()
    private static var cache: [String: [String]] = [:]

    private static func tonedSyllables(_ text: String) -> [String] {
        if let hit = cacheLock.withLock({ cache[text] }) { return hit }
        let s = NSMutableString(string: text)
        CFStringTransform(s, nil, kCFStringTransformMandarinLatin, false)
        var parts = (s as String).split(separator: " ").map(String.init)
        if parts.count != text.count {
            // Whole-phrase transform merged or split syllables; fall back to per-character.
            parts = text.map { ch -> String in
                let one = NSMutableString(string: String(ch))
                CFStringTransform(one, nil, kCFStringTransformMandarinLatin, false)
                return one as String
            }
        }
        cacheLock.withLock {
            if cache.count > 2000 { cache.removeAll() }
            cache[text] = parts
        }
        return parts
    }

    private static func plain(_ s: String) -> String {
        (s.applyingTransform(.stripDiacritics, reverse: false) ?? s)
            .lowercased()
            .replacingOccurrences(of: "v", with: "u")
    }
}

/// Pinyin syllables, pre-extracted at build time into `syllables.txt` (~410 entries, ~2 KB)
/// with fallback to `cn_dicts/8105.dict.yaml`, and warmed up off the main thread at launch.
enum Syllables {
    private static let table: (all: Set<String>, prefixes: Set<String>, open: Set<String>) = {
        let all = loadAll()
        var prefixes = Set<String>(), open = Set<String>()
        prefixes.reserveCapacity(all.count * 4)
        for syllable in all {
            for n in 1...syllable.count { prefixes.insert(String(syllable.prefix(n))) }
            for n in 1..<max(syllable.count, 1) { open.insert(String(syllable.prefix(n))) }
        }
        return (all, prefixes, open)
    }()

    private static func loadAll() -> Set<String> {
        let compact = LumaPaths.shared + "/syllables.txt"
        if let text = try? String(contentsOfFile: compact, encoding: .utf8) {
            let items = text.split(separator: "\n").map(String.init)
            if !items.isEmpty { return Set(items) }
        }
        let path = LumaPaths.shared + "/cn_dicts/8105.dict.yaml"
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        var set = Set<String>()
        for line in text.split(separator: "\n") {
            let fields = line.split(separator: "\t")
            if fields.count >= 2, !line.hasPrefix("#") { set.insert(String(fields[1])) }
        }
        return set
    }

    /// Loads the syllable table on a background queue so the first keystroke never blocks on disk I/O.
    static func warmUp() {
        DispatchQueue.global(qos: .userInitiated).async { _ = table.all.count }
    }

    static func isWhole(_ syllable: String) -> Bool { table.all.contains(syllable) }

    /// Whether a longer syllable begins with this one ("gu": gua, guang).
    static func canGrow(_ syllable: String) -> Bool { table.open.contains(syllable) }

    /// Re-spaces collapsed chunks in a preedit ("jin tian qizhenhao" → "jin tian qi zhen hao"),
    /// moving a UTF-16 caret along with the inserted spaces.
    static func respace(_ preedit: String, caret: Int) -> (String, Int) {
        var out = ""
        var newCaret = caret
        var consumed = 0  // UTF-16 units of the original preedit already copied
        var chunk = ""
        func flush() {
            guard !chunk.isEmpty else { return }
            let pieces = chunk.unicodeScalars.allSatisfy({ $0.isASCII }) ? split(chunk) : [chunk]
            var offset = 0
            for (i, piece) in pieces.enumerated() {
                if i > 0 {
                    out += " "
                    if caret > consumed + offset { newCaret += 1 }
                }
                out += piece
                offset += piece.utf16.count
            }
            consumed += chunk.utf16.count
            chunk = ""
        }
        for ch in preedit {
            if ch == " " || ch == "'" {
                flush()
                out.append(ch)
                consumed += 1
            } else {
                chunk.append(ch)
            }
        }
        flush()
        return (out, newCaret)
    }

    /// Splits a chunk into the fewest whole syllables, letting the last piece be a syllable
    /// still being typed. Returns the chunk unchanged when no split fits.
    static func split(_ chunk: String) -> [String] {
        let all = table.all
        let prefixes = table.prefixes
        let lower = chunk.lowercased()
        guard !all.isEmpty, chunk.count > 1, !all.contains(lower) else { return [chunk] }
        let chars = Array(chunk)
        let n = chars.count
        // best[i]: fewest pieces covering chars[i...]
        var best = [[String]?](repeating: nil, count: n + 1)
        best[n] = []
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: min(n, i + 6), to: i, by: -1) {
                let piece = String(chars[i..<j])
                let key = piece.lowercased()
                guard all.contains(key) || (j == n && prefixes.contains(key)), let tail = best[j] else { continue }
                if best[i] == nil || tail.count + 1 < best[i]!.count { best[i] = [piece] + tail }
            }
        }
        return best[0] ?? [chunk]
    }
}
