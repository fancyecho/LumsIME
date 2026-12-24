import AppKit

/// Where the lines of a field end. No field says; but a word that goes over the end of a line shows it,
/// and the next words in the same place can go by that. Kept from one day to the next, in numbers only:
/// how wide the window was, and how far in from its left the lines began and ended.
@MainActor
final class InlineMargins {
    static let shared = InlineMargins()

    private static let key = "inline.margins"
    private let defaults: UserDefaults?
    private var seen: [String: [[Double]]]

    /// (A field check keeps what it learns to itself.)
    init(defaults: UserDefaults? = CommandLine.arguments.contains("--inline-check") ? nil : .standard) {
        self.defaults = defaults
        seen = defaults?.dictionary(forKey: Self.key) as? [String: [[Double]]] ?? [:]
    }

    private func name(_ app: String, _ window: NSRect) -> String { "\(app) \(Int(window.width.rounded()))" }

    /// A line in `window` was seen to end at about `right` and the next to begin at `left`.
    func learn(app: String, window: NSRect, left: CGFloat, right: CGFloat, em: CGFloat) {
        guard right - left > em * 4 else { return }
        let name = name(app, window), l = Double(left - window.minX), r = Double(right - window.minX)
        var lines = seen[name] ?? []
        if let i = lines.firstIndex(where: { abs($0[0] - l) < 4 }) {
            // The last character of a line stands up to its own width short of the end: the furthest seen
            // is nearest. One much further in means that the page has been laid out afresh.
            let was = lines[i][1], now = r > was || was - r > Double(em) * 1.6 ? r : was
            guard now != was else { return }
            lines[i][1] = now
        } else {
            lines = Array(lines.suffix(5)) + [[l, r]]
        }
        if seen.count > 80 { seen = [:] }
        seen[name] = lines
        defaults?.set(seen, forKey: Self.key)
    }

    /// Where the line that `x` is on ends, when one like it has been seen. Of several, the nearest.
    func edge(app: String, window: NSRect, x: CGFloat, em: CGFloat) -> CGFloat? {
        let at = Double(x - window.minX)
        return seen[name(app, window)]?.filter { $0[0] <= at + 2 && $0[1] >= at - Double(em) }.map(\.[1]).min().map { window.minX + CGFloat($0) }
    }
}
