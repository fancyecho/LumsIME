import AppKit
import InputMethodKit

/// The questions a text field can be asked, whichever way it's reached: over InputMethodKit when
/// Luma is the input method, or directly in tests. Everything Luma concludes from the answers is
/// written once, here, so what the tests try is what runs.
@MainActor
protocol PageClient {
    /// The range being composed, in the document.
    func composedRange() -> NSRange
    func selection() -> NSRange
    /// Where `range` of the document is on screen, as far as the first line of it, and how much that was.
    func rect(of range: NSRange) -> (rect: NSRect, covered: NSRange)
    /// The line where a character of the text being composed begins, and its font.
    func line(at index: Int) -> (rect: NSRect, font: NSFont?)
    func text(in range: NSRange) -> String?
    /// Makes sure that what it's asked next is asked of the field, not answered from before. False when
    /// that can't be done.
    func refresh() -> Bool
    /// What else is told of a character, by name, for the log.
    func extras(at index: Int) -> String
    /// Whether `rect` comes back a line too high (see `IMKPageClient`); nil before that's known.
    var lifted: Bool? { get nonmutating set }
}

extension PageClient {
    func extras(at index: Int) -> String { "" }

    /// Asks where the text being composed stands.
    func inlineAnswers(_ text: String, start: NSRect?, window: NSRect?) -> InlineAnswers {
        var answers = InlineAnswers(start: start, window: window, screens: NSScreen.screens.map(\.frame))
        answers.kept = !refresh()
        let composed = composedRange(), length = text.utf16.count
        answers.marked = composed.location == NSNotFound ? nil : composed.length
        guard answers.marked ?? length == length else { return answers }
        answers.edges = edges(of: text)
        guard composed.location != NSNotFound else { return answers }
        // Line by line, from the fields that tell: each answer says how far along it goes.
        var runs: [InlineAnswers.Run] = [], at = 0
        while at < length, runs.count < 8 {
            let asked = NSRange(location: composed.location + at, length: length - at), (rect, covered) = rect(of: asked)
            guard covered.location == asked.location, covered.length > 0, covered.length <= asked.length, rect.height > 0 else { return answers }
            runs.append(.init(rect: rect, range: at..<(at + covered.length)))
            at += covered.length
        }
        let last = length > 1 ? rect(of: NSRange(location: composed.location + length - 1, length: 1)).rect : nil
        // The two ways of asking must agree on where the text begins: that also tells whether this one
        // comes back a line too high.
        if let told = runs.first?.rect, let first = answers.edges.first?.rect {
            guard abs(told.minX - first.minX) < max(2, first.height * 0.1), abs(told.height - first.height) < first.height * 0.25 else { return answers }
            let above = told.minY - first.minY
            guard abs(above) < first.height * 0.25 || abs(above - told.height) < first.height * 0.25 else { return answers }
            lifted = above > first.height * 0.5
        }
        guard let lifted else { return answers }
        func lowered(_ r: NSRect) -> NSRect { lifted ? r.offsetBy(dx: 0, dy: -r.height) : r }
        answers.runs = runs.map { .init(rect: lowered($0.rect), range: $0.range) }
        answers.last = last.map(lowered)
        return answers
    }

    /// Where each character begins, from the first on, as far as it's told. (Of a long text on one line,
    /// the first and the last few say enough.)
    private func edges(of text: String) -> [InlineAnswers.Edge] {
        var places: [Int] = [], at = 0
        for character in text {
            places.append(at)
            at += character.utf16.count
        }
        func edge(_ at: Int) -> InlineAnswers.Edge? {
            let rect = line(at: at).rect
            return rect.height > 0 && rect.origin != .zero ? .init(rect: rect, at: at) : nil
        }
        guard let first = places.first.flatMap(edge) else { return [] }
        var edges = [first], waiting = places.dropFirst()
        if places.count > 6, let last = edge(places.last!), abs(last.rect.midY - first.rect.midY) < first.rect.height / 2 { waiting = places.suffix(3) }
        for at in waiting {
            guard let next = edge(at) else { break }
            edges.append(next)
        }
        return edges
    }

    /// What comes after the caret, when the field will say.
    /// Where the text goes on after what's being composed. (Chromium may say that it's composed from the very
    /// beginning, whatever comes before it, while the caret is told rightly: the further of the two it is.)
    private var onward: Int? {
        let composed = composedRange(), chosen = selection()
        let ends = [composed.location != NSNotFound && composed.length > 0 ? NSMaxRange(composed) : nil, chosen.location != NSNotFound ? NSMaxRange(chosen) : nil]
        return ends.compactMap { $0 }.max()
    }

    func following() -> InlineFollowing {
        guard let end = onward else { return .unknown }
        guard let next = text(in: NSRange(location: end, length: 1)) else {
            // Nothing there. That it can read at all is told by the character before.
            return end > 0 && text(in: NSRange(location: end - 1, length: 1))?.isEmpty == false ? .nothing : .unknown
        }
        guard let first = next.first else { return .nothing }
        if first.isNewline { return .newLine }
        // The last few characters of all: whatever is below isn't writing.
        if let rest = text(in: NSRange(location: end, length: 40)), rest.count <= 12, !rest.dropLast(rest.last?.isNewline == true ? 1 : 0).contains(where: \.isNewline) { return .tail }
        return .writing
    }
}

extension PageClient {
    /// Where the next line of writing stands below the caret's, when the field tells it.
    func nextLine() -> NSRect? {
        guard let end = onward, let lifted else { return nil }
        let (here, covered) = rect(of: NSRange(location: end, length: 400))
        guard covered.location == end, (1..<400).contains(covered.length), here.height > 0 else { return nil }
        let next = rect(of: NSRange(location: NSMaxRange(covered), length: 1)).rect
        guard next.height > 0, next.midY < here.midY - 2 else { return nil }
        return lifted ? next.offsetBy(dx: 0, dy: -next.height) : next
    }
}

extension PageClient {
    /// Every answer there is to be had, in numbers, for `LumaSettings.trace`.
    func inventory(length: Int) -> String {
        func show(_ r: NSRect) -> String { String(format: "(%.1f %.1f %.1fx%.1f)", r.minX, r.minY, r.width, r.height) }
        func show(_ r: NSRange) -> String { r.location == NSNotFound ? "none" : "\(r.location)+\(r.length)" }
        func timed<T>(_ ask: () -> T) -> (T, String) { let t = CACurrentMediaTime(), v = ask(); return (v, String(format: "%.1fms", (CACurrentMediaTime() - t) * 1000)) }
        let (composed, t1) = timed { composedRange() }, (chosen, t2) = timed { selection() }
        var parts = ["marked \(show(composed)) \(t1)", "selected \(show(chosen)) \(t2)"]
        let base = composed.location == NSNotFound ? 0 : composed.location
        for asked in [NSRange(location: base, length: length), NSRange(location: 0, length: length), NSRange(location: base + max(0, length - 1), length: 1), NSRange(location: base + length, length: 0)] {
            let ((r, covered), t) = timed { rect(of: asked) }
            parts.append("rect[\(show(asked))] \(show(r)) covers \(show(covered)) \(t)")
        }
        parts.append("extras \(extras(at: 0))")
        for i in 0...length { let ((r, font), t) = timed { line(at: i) }; parts.append("line[\(i)] \(show(r)) font \(font?.pointSize ?? 0) \(t)") }
        return parts.joined(separator: "\n    ")
    }
}

/// What a field says comes after the caret.
enum InlineFollowing: Equatable {
    /// More of the same line.
    case writing
    /// A few more characters, and then nothing: no line below.
    case tail
    /// The line ends here, and there's more below.
    case newLine
    /// The end of the text.
    case nothing
    case unknown

    /// The rest of this line is known to be empty.
    var clear: Bool { self == .newLine || self == .nothing }
}

/// A client reached over InputMethodKit. What comes back over it isn't quite what the field said (macOS
/// 27, found by typing into real apps through it):
/// - The first answer about a character is kept, right or wrong, wherever the page has gone since, until
///   `refresh`.
/// - `line(at:)` is then right in every engine, once the field has set its text: for a frame or two after
///   a key, web engines speak of the text before, or of nothing at all.
/// - `rect(of:)` is answered by AppKit's own views alone, and comes back higher by its own height.
@MainActor
struct IMKPageClient: PageClient {
    let client: IMKTextInput
    private static var lifted: Bool?
    var lifted: Bool? {
        get { Self.lifted }
        nonmutating set { Self.lifted = newValue }
    }

    func refresh() -> Bool { IMKMemory.forget(client) }
    func composedRange() -> NSRange { client.markedRange() }
    func selection() -> NSRange { client.selectedRange() }
    func rect(of range: NSRange) -> (rect: NSRect, covered: NSRange) {
        var covered = NSRange(location: NSNotFound, length: 0)
        let rect = client.firstRect(forCharacterRange: range, actualRange: &covered)
        return (rect, covered)
    }
    func line(at index: Int) -> (rect: NSRect, font: NSFont?) {
        var rect = NSRect.zero
        let attributes = client.attributes(forCharacterIndex: index, lineHeightRectangle: &rect)
        return (rect, attributes?.values.lazy.compactMap { $0 as? NSFont }.first)
    }
    func text(in range: NSRange) -> String? { client.attributedSubstring(from: range)?.string }
    /// (Not the type's name, which says something of the page.)
    func extras(at index: Int) -> String {
        var rect = NSRect.zero
        return (client.attributes(forCharacterIndex: index, lineHeightRectangle: &rect) ?? [:]).filter { !($0.value is NSFont) }
            .map { "\($0.key)=\($0.value)" }.sorted().joined(separator: " ")
    }
}

/// What InputMethodKit keeps of a field's answers, and how to make it ask again. (Where it can't be told,
/// setting the text once more does it, if it's another text: see InlineComposer.)
@MainActor
enum IMKMemory {
    private typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
    /// Sent as a message: what's handed over is a stand-in that passes messages on.
    private static let send = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "objc_msgSend").map { unsafeBitCast($0, to: Setter.self) }
    /// (With `true` it would keep the first character's.)
    private static let clear = NSSelectorFromString("invalidateAttributesCacheForAllIndex:")
    private static let flags = ["setCurrentAttributesCacheValid:", "setCurrentIndexZeroAttributeCacheValid:"].map(NSSelectorFromString)

    /// False when it can't be told.
    static func forget(_ client: IMKTextInput) -> Bool {
        let object = client as AnyObject, kind: AnyClass = type(of: object)
        guard let send, ([clear] + flags).allSatisfy({ name in
            class_getInstanceMethod(kind, name).flatMap(method_getTypeEncoding).map { String(cString: $0).hasPrefix("v20@0:8B16") } ?? false
        }) else { return false }
        ([clear] + flags).forEach { send(object, $0, false) }
        return true
    }
}

/// What an app draws its text with, as far as it matters: how it rounds its numbers.
enum TextEngine {
    case system, chromium, gecko

    @MainActor private static var known: [String: TextEngine] = [:]

    @MainActor static func of(_ app: String?) -> TextEngine {
        guard let app else { return .system }
        if let hit = known[app] { return hit }
        let url = NSRunningApplication.runningApplications(withBundleIdentifier: app).first?.bundleURL
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app)
        let engine = url.map { look(in: $0) } ?? .system
        known[app] = engine
        return engine
    }

    /// By what's in the app's bundle: Chromium brings its renderer helpers, Gecko its XUL library.
    static func look(in bundle: URL) -> TextEngine {
        let fm = FileManager.default, frameworks = bundle.appendingPathComponent("Contents/Frameworks")
        if fm.fileExists(atPath: bundle.appendingPathComponent("Contents/MacOS/XUL").path)
            || fm.fileExists(atPath: frameworks.appendingPathComponent("XUL").path) { return .gecko }
        let names = (try? fm.contentsOfDirectory(atPath: frameworks.path)) ?? []
        if names.contains(where: { $0.contains("Helper (Renderer)") || $0.hasPrefix("Chromium Embedded") || $0.hasPrefix("Electron Framework") }) {
            return .chromium
        }
        // Browsers keep the helpers inside their own framework.
        for name in names where name.hasSuffix("Framework.framework") {
            let helpers = frameworks.appendingPathComponent(name + "/Helpers")
            if ((try? fm.contentsOfDirectory(atPath: helpers.path)) ?? []).contains(where: { $0.contains("(Renderer)") }) { return .chromium }
        }
        return .system
    }

    /// Chromium rounds its answers down to whole points, so a word seems to end up to a point early and
    /// its last stroke would keep a black tip. This is how far on to go: up to the caret, not over it.
    var slack: CGFloat {
        switch self {
        case .chromium: return 1.6
        case .gecko: return 0.8
        case .system: return 0
        }
    }

    /// Whether it draws a line under text being composed whatever it's asked for, along the bottom of the
    /// characters' place. (Gecko draws one as well, but higher, where the letters come down to it.)
    var underlines: Bool { self == .chromium }

    /// Whether the size of type it tells is the size it draws with: Chromium and Gecko always say 12.
    var tellsType: Bool { self == .system }

    /// The attribute that leaves the composed text plain. Whatever underline an input method asks for,
    /// the system puts one of its own in its place, in the accent colour, except on text marked this way
    /// (a dictation's): that gets a clear one. AppKit and WebKit then draw none; Chromium and Gecko
    /// always draw one, and take the colour of the text for it, so it's tinted with the word.
    static let plain: [NSAttributedString.Key: Any] = [NSAttributedString.Key("IMKDictationHilight"): 0]
}

/// The window a field is in, by the system's own list of what's on screen. (Where windows are is
/// open to any app; what's in them or what they're called is not, and isn't asked.)
struct PageWindow: Equatable {
    var id: CGWindowID
    var frame: NSRect

    /// The app's own window at a point. Others may lie over it, clear as glass (a dock, a screen ruler),
    /// so the first one under the point needn't be it.
    static func at(_ point: CGPoint, of app: String? = nil) -> PageWindow? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let top = NSScreen.screens.first?.frame.maxY else { return nil }
        let own = ProcessInfo.processInfo.processIdentifier
        let owners = Set(app.map { NSRunningApplication.runningApplications(withBundleIdentifier: $0).map(\.processIdentifier) } ?? [])
        var other: PageWindow?
        for info in list {
            guard let owner = info[kCGWindowOwnerPID as String] as? pid_t, owner != own, (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let window = PageWindow(info, top: top), window.frame.contains(point) else { continue }
            if owners.contains(owner) { return window }
            // (An app may show a field in a window that another process keeps for it.)
            if other == nil, (0...8).contains(info[kCGWindowLayer as String] as? Int ?? 99) { other = window }
        }
        return other
    }

    /// Where it is now; nil once it's gone.
    static func frame(of id: CGWindowID) -> NSRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]], let info = list.first,
              info[kCGWindowIsOnscreen as String] as? Bool == true, let top = NSScreen.screens.first?.frame.maxY else { return nil }
        return PageWindow(info, top: top)?.frame
    }

    init(id: CGWindowID, frame: NSRect) {
        self.id = id
        self.frame = frame
    }

    private init?(_ info: [String: Any], top: CGFloat) {
        guard let id = info[kCGWindowNumber as String] as? CGWindowID, let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds) else { return nil }
        self.init(id: id, frame: NSRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height))
    }
}
