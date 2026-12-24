import AppKit

/// What a text field answered when asked about the text Luma is composing in it.
///
/// There is no list of apps that can show 描红, and no way to keep one: what matters is the field,
/// and apps change. So each time, the field is asked, and only what its answers prove is used.
///
/// The answer every engine gives, and gives right (AppKit, WebKit, Chromium, Gecko), is where each
/// character begins. Where a stretch of text lies is told by AppKit alone.
struct InlineAnswers: Equatable {
    /// One line's worth of the composed text: where it is, and which part (UTF-16) it covers.
    struct Run: Equatable {
        var rect: NSRect
        var range: Range<Int>
    }

    /// Where a character begins: the line there, and its place (UTF-16) in the composed text.
    struct Edge: Equatable {
        var rect: NSRect
        var at: Int
    }

    /// How much text the field says is being composed; nil when it can't say.
    var marked: Int?
    /// Where the characters begin, from the first on, as far as it told. What the last key added may be
    /// missing: a web engine speaks of the text before for a frame or two.
    var edges: [Edge] = []
    /// The composed text, line by line, from a field that tells.
    var runs: [Run] = []
    /// Its last character, asked for by itself.
    var last: NSRect?
    /// Where the caret was before the composing began.
    var start: NSRect?
    /// The size of its type and of a character in it, when known from elsewhere: told, or seen before.
    var type: CGFloat?
    var em: CGFloat?
    /// These may be the answers it gave before, not what it would say now.
    var kept = false
    /// How much further on the last character may reach than its rounded numbers say.
    var slack: CGFloat = 0
    /// The window the field is in, and the displays.
    var window: NSRect?
    var screens: [NSRect] = []
}

/// Why a field gets the candidate bar instead.
enum InlineRefusal: String, Codable {
    /// It didn't put the text being composed into its line.
    case notShown
    /// It won't say where anything is.
    case silent
    /// It gives the same spot whatever it's asked about.
    case stuck
    /// It gives sizes no writing has.
    case nonsense
    /// It says the text is somewhere it can't be seen.
    case elsewhere

    /// For the input menu.
    var words: String {
        switch self {
        case .notShown: return L10n.t("inline.why.not_shown", fallback: "它不把正在打的字显示在行里")
        case .silent: return L10n.t("inline.why.silent", fallback: "它没说字在哪里")
        case .stuck: return L10n.t("inline.why.stuck", fallback: "它说不清每个字的位置")
        case .nonsense: return L10n.t("inline.why.nonsense", fallback: "它给的位置对不上")
        case .elsewhere: return L10n.t("inline.why.elsewhere", fallback: "它的输入框不在看得见的地方")
        }
    }
}

/// Where the composed text stands, as far as the answers prove it.
struct InlineGeometry: Equatable {
    /// Told by the field, line by line or character by character; or worked out from how far its
    /// caret has moved; or not asked yet, but where it must be going by the key before.
    enum Source { case asked, edges, travelled, foreseen }

    var runs: [InlineAnswers.Run]
    var source: Source
    /// The width of one Chinese character here.
    var em: CGFloat
    /// That width was seen between two characters, not guessed from the height of the line.
    var measured = true
    /// The answers prove that the field sets the text as it says: one spot alone proves little.
    var sure = true
    /// Where characters begin, by their place (UTF-16) in the text.
    var edges: [Int: CGFloat] = [:]

    var height: CGFloat { runs.last?.rect.height ?? 0 }
    var end: NSRect { runs.last?.rect ?? .zero }

    /// The rectangles that `range` of `text` fills, one a line. Where a character begins is known, or
    /// else shared out: a Chinese one takes a full measure, a letter about half.
    func rects(_ range: Range<Int>, in text: String) -> [NSRect] {
        let units = InlineFit.measures(text)
        return runs.compactMap { run in
            let part = range.clamped(to: run.range)
            guard !part.isEmpty, run.range.upperBound <= units.count else { return nil }
            let total = units[run.range].reduce(0, +)
            guard total > 0 else { return nil }
            func x(_ at: Int) -> CGFloat {
                if at == run.range.upperBound { return run.rect.maxX }
                return edges[at] ?? run.rect.minX + run.rect.width * units[run.range.lowerBound..<at].reduce(0, +) / total
            }
            let from = x(part.lowerBound)
            return NSRect(x: from, y: run.rect.minY, width: max(0, x(part.upperBound) - from), height: run.rect.height)
        }
    }

    /// Where `next` will stand, set in the place of this text: it begins where this does, and goes on
    /// by the measure of its characters. Only on one line.
    func foreseen(_ next: String, slack: CGFloat) -> InlineGeometry? {
        guard runs.count == 1, let line = runs.first?.rect else { return nil }
        return Self.foreseen(next, at: line.minX, y: line.minY, height: line.height, em: em, slack: slack)
    }

    static func foreseen(_ text: String, at x: CGFloat, y: CGFloat, height: CGFloat, em: CGFloat, slack: CGFloat) -> InlineGeometry {
        let units = InlineFit.measures(text), length = units.count
        var edges: [Int: CGFloat] = [:], along = x
        for (at, unit) in units.enumerated() where unit > 0 {
            edges[at] = along
            along += unit * em
        }
        return InlineGeometry(runs: [.init(rect: NSRect(x: x, y: y, width: along - x + slack, height: height), range: 0..<length)],
                              source: .foreseen, em: em, sure: false, edges: edges)
    }
}

/// Weighs a field's answers. Pure, so every way a field has been seen to answer is a test.
enum InlineFit {
    /// How wide each UTF-16 unit of `text` is, in Chinese characters.
    static func measures(_ text: String) -> [CGFloat] {
        text.flatMap { ch -> [CGFloat] in
            let n = ch.utf16.count, width: CGFloat = ch.isASCII ? (ch == " " ? 0.3 : "ijlft'.,".contains(ch) ? 0.32 : "mwMW".contains(ch) ? 0.82 : 0.56) : 1
            return [width] + Array(repeating: 0, count: n - 1)
        }
    }

    /// How wide `text` can be, in line heights: fonts and line heights differ, but not without limit.
    static func plausible(_ text: Substring) -> ClosedRange<CGFloat> {
        let han = CGFloat(text.filter { !$0.isASCII }.count), other = CGFloat(text.count) - han
        return (han * 0.4 + other * 0.1)...(han * 1.35 + other * 1.05)
    }

    private static func tall(_ r: NSRect) -> Bool { (7...220).contains(r.height) && r.width.isFinite && r.minX.isFinite && r.minY.isFinite }

    static func judge(_ text: String, _ a: InlineAnswers) -> Result<InlineGeometry, Refused> {
        let length = text.utf16.count
        guard length > 0 else { return .failure(Refused(.notShown)) }
        if let marked = a.marked, marked != length { return .failure(Refused(.notShown)) }

        func visible(_ r: NSRect) -> Bool {
            guard a.screens.contains(where: { $0.insetBy(dx: -2, dy: -2).contains(CGPoint(x: r.midX, y: r.midY)) }) else { return false }
            return a.window.map { $0.insetBy(dx: -4, dy: -4).contains(CGPoint(x: r.maxX, y: r.midY)) } ?? true
        }
        func seen(_ found: InlineGeometry) -> Result<InlineGeometry, Refused> {
            guard visible(found.end) else { return .failure(Refused(.elsewhere)) }
            var found = found
            found.runs[found.runs.count - 1].rect.size.width += a.slack
            return .success(found)
        }

        let answered = a.runs.filter { tall($0.rect) }
        // 1. The field knows where each part is.
        if !answered.isEmpty, answered.count == a.runs.count, answered[0].range.lowerBound == 0, answered.last!.range.upperBound == length,
           answered.contains(where: { $0.rect.width > max(3, $0.rect.height * 0.12) }) {
            let units = Array(text.utf16)
            for run in answered {
                let part = String(decoding: units[run.range], as: UTF16.self)
                guard plausible(part[...]).contains(run.rect.width / run.rect.height) else { return .failure(Refused(.nonsense)) }
            }
            let end = answered.last!.rect
            // Asked again about the last character alone, it must agree with itself.
            if let last = a.last, tall(last), abs(last.maxX - end.maxX) > max(3, end.height * 0.3) || abs(last.midY - end.midY) > end.height / 2 {
                return .failure(Refused(.nonsense))
            }
            return seen(geometry(answered, .asked, text))
        }

        // 2. It knows where each character begins.
        let first = a.edges.first.flatMap { $0.at == 0 && tall($0.rect) ? $0.rect : nil }
        if let first {
            let found = walk(text, a, first)
            // Two characters a character apart outweigh where the caret seemed to be.
            if case .success(let steps) = found, steps.sure { return seen(steps) }
            if !ahead(first, of: a.start) { return found.flatMap(seen) }
        }

        // 3. It only knows its caret. That is enough on one line: what was typed lies between where
        // the caret was and where it is.
        guard let start = a.start, tall(start), let now = first ?? answered.last?.rect else {
            return .failure(Refused(a.marked == nil && a.edges.isEmpty ? .notShown : .silent))
        }
        guard abs(now.midY - start.midY) < start.height / 3 else { return .failure(Refused(.stuck)) }
        let moved = now.minX - start.minX
        guard moved > 1 else { return .failure(Refused(.stuck)) }
        guard plausible(text[...]).contains(moved / now.height) else { return .failure(Refused(.nonsense)) }
        return seen(geometry([.init(rect: NSRect(x: start.minX, y: now.minY, width: moved, height: now.height), range: 0..<length)], .travelled, text))
    }

    /// The place told for the first character lies further along the line than where the word began, so
    /// it isn't the character's but the caret's.
    static func ahead(_ first: NSRect, of start: NSRect?) -> Bool {
        guard let start, tall(start) else { return false }
        return abs(first.midY - start.midY) < start.height / 2 && first.minX - start.minX > max(2.5, first.height * 0.15)
    }

    /// Follows the text from character to character.
    private static func walk(_ text: String, _ a: InlineAnswers, _ first: NSRect) -> Result<InlineGeometry, Refused> {
        // Where a word begins is where the caret was, or left of it (centred text, or a full field that
        // slides), or on a line nearby (the word was carried over, or the box grew), in the same type.
        if let start = a.start, tall(start) {
            guard (0.6...1.7).contains(first.height / start.height), abs(first.midY - start.midY) < first.height * 4 else { return .failure(Refused(.nonsense)) }
        }
        let units = measures(text), length = units.count
        var lines: [(rect: NSRect, from: Int)] = [(first, 0)], edges = [0: first.minX], steps: [CGFloat] = [], told = 0, before = first, moved = false
        for edge in a.edges.dropFirst() {
            guard tall(edge.rect), edge.at > told, edge.at < length else { break }
            if abs(edge.rect.midY - before.midY) < before.height / 2 {
                let step = edge.rect.minX - before.minX, share = units[told..<edge.at].reduce(0, +)
                guard step > 0.5 else { return .failure(Refused(.stuck)) }
                let part = String(decoding: Array(text.utf16)[told..<edge.at], as: UTF16.self)
                guard plausible(part[...]).contains(step / before.height) else { return .failure(Refused(.nonsense)) }
                if share == CGFloat(part.count) { steps.append(step / share) }
                // (Those in between that weren't asked about.)
                var along = before.minX
                for at in told..<edge.at where units[at] > 0 {
                    edges[at] = along
                    along += units[at] * step / share
                }
                moved = true
            } else {
                // On to the next line: below, and back towards its beginning.
                guard edge.rect.midY < before.midY, edge.rect.minX < before.minX else { return .failure(Refused(.nonsense)) }
                lines.append((edge.rect, edge.at))
            }
            edges[edge.at] = edge.rect.minX
            (told, before) = (edge.at, edge.rect)
        }
        let height = first.height, measured = steps.isEmpty ? nil : steps.sorted()[steps.count / 2]
        let type = a.type.flatMap { (0.45...1.05).contains($0 / height) ? $0 : nil }
        let em = measured ?? a.em.flatMap { (0.4...1.35).contains($0 / height) ? $0 : nil } ?? type ?? height * 0.72
        // What the last key added isn't told yet; it follows on.
        var along = edges[told]!
        for at in told..<length where units[at] > 0 {
            edges[at] = along
            along += units[at] * em
        }
        let runs = lines.enumerated().map { n, line -> InlineAnswers.Run in
            let to = n + 1 < lines.count ? lines[n + 1].from : length, tail = (line.from..<to).last { units[$0] > 0 }!
            let end = edges[tail]! + units[tail] * em
            return .init(rect: NSRect(x: line.rect.minX, y: line.rect.minY, width: end - line.rect.minX, height: line.rect.height), range: line.from..<to)
        }
        // Without a word on how much is being composed, one spot isn't enough to say it's there at all.
        if a.marked == nil, !moved { return .failure(Refused(.notShown)) }
        return .success(InlineGeometry(runs: runs, source: .edges, em: em, measured: measured != nil || a.em != nil || type != nil, sure: moved, edges: edges))
    }

    struct Refused: Error, Equatable {
        let why: InlineRefusal
        init(_ why: InlineRefusal) { self.why = why }
    }

    private static func geometry(_ runs: [InlineAnswers.Run], _ source: InlineGeometry.Source, _ text: String) -> InlineGeometry {
        let units = measures(text), run = runs.max { $0.range.count < $1.range.count }!
        let total = units[run.range].reduce(0, +)
        return InlineGeometry(runs: runs, source: source, em: total > 0 ? run.rect.width / total : run.rect.height * 0.72)
    }
}

/// How each app has done with 描红, and what the user has said about it.
///
/// An app that has turned it down twice and never managed it goes straight to the candidate bar, so
/// nobody waits on a question whose answer is known. It's asked afresh the next day, and when the app
/// or Luma is updated.
struct InlineRecord: Codable, Equatable {
    var version = ""
    var good = 0
    var bad = 0
    var why: InlineRefusal?
    /// The day of the last failure: tomorrow it may try again.
    var day: Int?

    static var today: Int { Int(Date().timeIntervalSince1970 / 86400) }
    var hopeless: Bool { good == 0 && bad >= 2 && day == Self.today }

    mutating func note(_ why: InlineRefusal?) {
        if let why {
            bad = min(bad + 1, 99)
            day = Self.today
            self.why = why
        } else {
            good = min(good + 1, 3)
            bad = 0
            day = nil
            self.why = nil
        }
    }
}

/// The user's word on one app: it outweighs anything Luma has seen there.
enum InlineChoice: String, CaseIterable {
    case auto, inline, bar
}

@MainActor
final class InlineApps {
    static let shared = InlineApps()

    /// Fields that act on the text while it's still being composed: a launcher searches for whatever
    /// stands in it, so a guess there would be searched for. They keep the letters in the line.
    static let launchers: Set<String> = ["com.apple.Spotlight", "com.raycast.macos", "com.runningwithcrayons.Alfred",
                                         "com.runningwithcrayons.Alfred-Preferences", "com.obdev.LaunchBar"]

    private static let recordsKey = "inline.records", choicesKey = "inline.choices"
    private var records: [String: InlineRecord]
    private(set) var choices: [String: InlineChoice]
    private let defaults: UserDefaults
    private let version: (String) -> String

    init(defaults: UserDefaults = .standard, version: @escaping (String) -> String = InlineApps.installedVersion) {
        self.defaults = defaults
        self.version = version
        records = defaults.data(forKey: Self.recordsKey).flatMap { try? JSONDecoder().decode([String: InlineRecord].self, from: $0) } ?? [:]
        choices = (defaults.dictionary(forKey: Self.choicesKey) as? [String: String] ?? [:]).compactMapValues(InlineChoice.init)
    }

    /// Goes up whenever Luma learns a better way to ask, so what it concluded the old way is forgotten.
    private nonisolated static let ways = 2

    nonisolated static func installedVersion(_ app: String) -> String {
        let bundle = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app).flatMap(Bundle.init(url:))
        return "\(bundle?.infoDictionary?["CFBundleVersion"] as? String ?? "") · \(ways)"
    }

    /// The apps the user has sent back to the candidate bar.
    var barApps: [String] { choices.filter { $0.value == .bar }.keys.sorted() }

    func choice(_ app: String?) -> InlineChoice { app.flatMap { choices[$0] } ?? .auto }

    func choose(_ choice: InlineChoice, for app: String) {
        choices[app] = choice == .auto ? nil : choice
        records[app] = nil  // and start over: the user may be trying it again
        defaults.set(choices.mapValues(\.rawValue), forKey: Self.choicesKey)
        save()
    }

    func record(_ app: String?) -> InlineRecord? {
        guard let app, let record = records[app], record.version == version(app) else { return nil }
        return record
    }

    /// How it goes in `app`, in a line for the input menu; nil before anything has been typed there.
    func status(_ app: String) -> String? {
        if choice(app) == .auto, Self.launchers.contains(app) {
            return L10n.t("inline.status.launcher", fallback: "候选栏：它边打边搜，行里得是拼音")
        }
        guard choice(app) != .bar, let record = record(app) else { return nil }
        if let why = record.why, record.bad > 0 { return L10n.f("inline.status.bar", fallback: "候选栏：%@", why.words) }
        return record.good > 0 ? L10n.t("inline.status.inline", fallback: "描红：位置都对得上") : nil
    }

    /// Whether to try 描红 here at all; the field's own answers still decide.
    func worthTrying(_ app: String?) -> Bool {
        switch choice(app) {
        case .bar: return false
        case .inline: return true
        case .auto:
            if let app, Self.launchers.contains(app) { return false }
            return record(app)?.hopeless != true || LumaSettings.tracing
        }
    }

    /// Notes how one word went: nil when 描红 worked. Nothing about the text itself is kept.
    func note(_ why: InlineRefusal?, in app: String?) {
        guard let app else { return }
        var record = record(app) ?? InlineRecord(version: version(app))
        let before = record
        record.note(why)
        guard record != before else { return }
        records[app] = record
        save()
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(records), forKey: Self.recordsKey)
    }
}
