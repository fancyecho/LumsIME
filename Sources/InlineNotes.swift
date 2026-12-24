import AppKit

/// The strip beside the word: the letters being typed, or the other readings, with where each part
/// goes. Worked out apart from any window, so it can be tested.
///
/// The readings are notes in a margin, not a list to get through. Only as many as can be taken in at a
/// glance stand there at a time, each whole and all inside the field; the rest wait for a key.
struct InlineNotes: Equatable {
    enum Kind: Equatable { case letters, readings }
    enum Entry: Equatable { case word(Int), page(Int) }

    struct Mark {
        var text: String
        var at: CGPoint  // the left end of its baseline
        var font: NSFont
        var strength: Double
        /// Someone else's note: in the other of the two inks (see `Reading.other`).
        var other = false
        /// What it belongs to, for the pointer.
        var entry: Entry?
    }

    let kind: Kind
    let frame: NSRect
    /// How far in from its near end the paper comes up, and from its top and bottom.
    var fade: CGFloat = 14
    var soft: CGFloat = 0
    /// The page's own paper is cleared under each of these, not under the whole strip.
    var grounds: [NSRect] = []
    var marks: [Mark] = []
    var zones: [(rect: NSRect, entry: Entry)] = []
    var pick: ((Entry) -> Void)?
    /// What it shows, to tell one strip from the next.
    let key: String
    /// Which of the screens it is, and how many there are.
    var screen = 0, screens = 1

    static func == (a: InlineNotes, b: InlineNotes) -> Bool { a.kind == b.kind && a.frame == b.frame && a.key == b.key }

    /// `pointed`: what the pointer is on, which stands out.
    func image(_ side: PageLayers.Side, hue: PageLayers.Hue, scale: CGFloat, pointed: Entry? = nil) -> CGImage? {
        let size = CGSize(width: frame.width * scale, height: frame.height * scale)
        guard size.width >= 1, size.height >= 1,
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        for mark in marks {
            let strength = mark.entry != nil && mark.entry == pointed ? 1 : mark.strength
            let color: NSColor
            if mark.other, let ink = NSColor(cgColor: hue.other.color(side, sure: 1)) {
                color = ink.withAlphaComponent(min(1, strength * 1.3))
            } else {
                color = side == .light ? NSColor(srgbRed: 0.11, green: 0.11, blue: 0.1, alpha: strength)
                    : NSColor(srgbRed: 0.96, green: 0.94, blue: 0.91, alpha: min(1, strength * 1.12))
            }
            (mark.text as NSString).draw(at: CGPoint(x: mark.at.x, y: mark.at.y + mark.font.descender), withAttributes: [.font: mark.font, .foregroundColor: color])
        }
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    /// The letters of the syllable being typed, small, just after the caret.
    static func letters(_ text: String, beside end: NSRect, size: CGFloat) -> InlineNotes {
        let font = NSFont.systemFont(ofSize: min(24, max(11, (size * 0.66).rounded())))
        let width = ceil((text as NSString).size(withAttributes: [.font: font]).width), gap = max(6, size * 0.34)
        let frame = NSRect(x: end.maxX + 3, y: end.minY, width: gap + width + 14, height: end.height).integral
        let base = end.midY - frame.minY - size * 0.36
        return InlineNotes(kind: .letters, frame: frame, fade: 6, grounds: [NSRect(origin: .zero, size: frame.size)],
                           marks: [.init(text: text, at: CGPoint(x: gap, y: base), font: font, strength: 0.5)], key: text)
    }

    // MARK: - The other readings

    struct Reading: Equatable {
        var text: String
        var label: String
        /// The model's. It has no sign of its own: it's written in the other ink, as each reader of a
        /// book printed in two colours has theirs.
        var other = false
        /// One of Rime's that the model has come to as well: only its number is in that ink.
        var seconded = false
        /// In the lane after Rime's own (see CandidateArrangement), where the model's arrive.
        var lane = false
    }

    /// How a reading is written beside `lead`. A long one that says nearly the same shows only where it
    /// differs, with a character before to place it by: that's what there is to choose, and to look for
    /// it in two whole sentences is work.
    static func brief(_ text: String, beside lead: String) -> String {
        let a = Array(text), b = Array(lead)
        let same = zip(a, b).prefix { $0 == $1 }.count
        if b.count >= 4, same == b.count, a.count > b.count { return "⋯" + String(a[same...]) }  // it goes on
        if a.count > 5, a.count == b.count, same >= 3 {
            let tail = zip(a.reversed(), b.reversed()).prefix { $0 == $1 }.count
            let to = tail > 2 ? a.count - tail + 1 : a.count
            return "⋯" + String(a[(same - 1)..<to]) + (to < a.count ? "⋯" : "")
        }
        return a.count > 8 ? String(a.prefix(4)) + "⋯" + String(a.suffix(2)) : text
    }

    /// Shares the readings out over screens: the first few of Rime's and then the model's on the first,
    /// the rest after. `widths` are the readings', in order, with their numbers; the lane begins at
    /// `lane`. `reserve` is kept for the lane whether or not anything is in it yet, so that what arrives
    /// there moves nothing.
    static func screens(_ widths: [CGFloat], lane: Int, gap: CGFloat, room: CGFloat, reserve: CGFloat, turning: CGFloat, most: Int = 4) -> [[Int]] {
        var out: [[Int]] = [], own = Array(widths.indices.prefix(lane)), others = Array(widths.indices.dropFirst(lane))
        func take(_ list: inout [Int], from start: CGFloat, within limit: CGFloat, atLeast least: Int, most: Int) -> (taken: [Int], end: CGFloat) {
            var taken: [Int] = [], at = start
            while let next = list.first, taken.count < most {
                let to = at + (at > 0 ? gap : 0) + widths[next]
                guard to <= limit || taken.count < least else { break }
                taken.append(next)
                list.removeFirst()
                at = to
            }
            return (taken, at)
        }
        while !own.isEmpty || !others.isEmpty {
            let first = out.isEmpty, limit = room - turning
            let (mine, at) = take(&own, from: 0, within: limit - (first && reserve > 0 ? reserve + gap : 0), atLeast: first || others.isEmpty ? 1 : 0, most: most)
            // (On the first screen one of the model's always shows, beside at least one of Rime's.)
            let theirs = take(&others, from: at, within: limit, atLeast: first || mine.isEmpty ? 1 : 0, most: most).taken
            out.append(mine + theirs)
        }
        return out
    }

    /// Where the readings may go.
    struct Place {
        /// The end of the word, and where its line (or its part of it) begins.
        var end: NSRect, lineStart: CGFloat
        /// The size of the type.
        var size: CGFloat
        /// Writing goes on after the caret; or there is none anywhere after it; or where the next line stands.
        var follows = false, alone = false, next: NSRect?
        /// The part of the screen the page is in, and where the field's lines end if that's known.
        var room: NSRect, edge: CGFloat?
    }

    /// The other readings. In the word's own line when there's room there, at the text's own size; beside
    /// very large type in two rows, together exactly as tall as it. Otherwise in the next line's place, or
    /// the one above when the window ends there.
    ///
    /// - `screen`: which to show; the one `chosen` is on goes first. `more`: Rime has pages before or after.
    /// - `awaits`: the model has been or will be asked, so its place is kept.
    static func readings(_ list: [Reading], chosen: Int, screen: Int = 0, more: (back: Bool, on: Bool), awaits: Bool = false, at place: Place,
                         pick: @escaping (Entry) -> Void) -> InlineNotes? {
        let (end, size, room) = (place.end, place.size, place.room), lead = list.first?.text ?? "", others = Array(list.dropFirst())
        guard !others.isEmpty else { return nil }
        let big = size >= 34
        let n: CGFloat = big ? floor((size - 2) / 2) : max(14, min((size * 0.96).rounded(), max(14, end.height - 2)))
        let words = NSFont.systemFont(ofSize: n), strong = NSFont.systemFont(ofSize: n, weight: .semibold)
        let digits = NSFont.monospacedDigitSystemFont(ofSize: max(9.5, (n * 0.58).rounded()), weight: .medium)
        let slot = digits.pointSize * 0.66 + 3, gap = n, turning = n * 1.4
        let texts = others.map { brief($0.text, beside: lead) }
        let widths = texts.map { slot + ceil(($0 as NSString).size(withAttributes: [.font: strong]).width) }
        let lane = others.firstIndex(where: \.lane) ?? others.count

        // Beside the word, up to where the field ends. Not knowing where that is, about half of what's left
        // of the window: a field ends well before it more often than not.
        let from = end.maxX + size * (big ? 0.62 : 1.3)
        let known = place.edge.map { min($0, room.maxX - 12) }
        let beside = known.map { min($0 - from, n * 24) } ?? min((room.maxX - 12 - from) * 0.58, n * 17), under = min(room.width - 40, max(n * 20, 260))
        // (One reading alone there would only be half an answer: under the word there's room for more.)
        let least = widths.count == 1 ? widths[0] : widths[0] + gap + widths[lane < widths.count ? max(lane, 1) : 1] + (widths.count > 2 || more.on ? turning : 0)
        let inLine = !place.follows && (big ? from + gridWidth(widths, slot, gap, n) <= room.maxX - 12 : least <= beside)

        // One row of them; or, beside big type, all in rows of three.
        let grid = big && inLine, row = big ? n * (grid ? 1 : 1.4) + (grid ? 2 : 0) : max(end.height, n * 1.12)
        let split = grid ? [Array(widths.indices)] : screens(widths, lane: lane, gap: gap, room: inLine ? beside : under,
                                                           reserve: awaits || lane < widths.count ? max(n * 3.7, lane < widths.count ? min(widths[lane], n * 6) : 0) : 0, turning: turning)
        let now = chosen > 0 ? split.firstIndex { $0.contains(chosen - 1) } ?? 0 : max(0, min(screen, split.count - 1))
        let shown = split[now], per = grid ? min(3, shown.count) : shown.count, rows = (shown.count + per - 1) / per
        let back = more.back || now > 0, on = more.on || now < split.count - 1

        var starts: [CGFloat] = [], wide: CGFloat = 0
        for c in 0..<per {
            starts.append(wide)
            wide += (grid ? column(widths, c, per, slot, n) : widths[shown[c]]) + gap
        }
        wide += (back ? n * 0.7 : 0) + (on ? n * 0.7 : 0) - (back || on ? n * 0.45 : gap)

        let height = grid ? max(end.height, row * CGFloat(rows)) : row * CGFloat(rows)
        var x = from, mid = end.midY, soft: CGFloat = grid ? 0 : 2.5
        if !inLine {
            x = max(room.minX + 14, min(place.lineStart - slot, min(room.maxX - 14, known ?? .infinity) - wide))
            if let next = place.next, rows == 1, end.midY - next.midY < end.height * 3 {
                (mid, soft) = (next.midY, 0)  // the next line's place exactly: what's written there gives way
            } else if place.alone {
                // Clear of the field it may be in, whose edge can be a good way below the words.
                mid = end.minY - max(end.height * 0.75, 15) - height / 2
            } else {
                (mid, soft) = (end.minY - height / 2, 0)
            }
            if mid - height / 2 < room.minY + 2 { mid = end.maxY + height / 2 + (place.alone ? max(end.height * 0.75, 15) : 0) }
        }
        // (Where it lies over writing, no more than a character at either end is caught half faded.)
        let before: CGFloat = inLine ? x - end.maxX - 2.5 : max(12, n), after: CGFloat = inLine ? 26 : max(12, n)
        let frame = NSRect(x: x - before, y: mid - height / 2, width: before + wide + after, height: height).integral
        var notes = InlineNotes(kind: .readings, frame: frame, fade: inLine ? 3 : before - 4, soft: soft, pick: pick,
                                key: shown.map { "\(others[$0].label)\(texts[$0])\(others[$0].other)\(others[$0].seconded)" }.joined(separator: " ") + "#\(chosen)\(back)\(on)",
                                screen: now, screens: split.count)
        // Where the strip begins is rounded to whole points; what stands in it isn't moved by that.
        let origin = x - frame.minX, top = mid - frame.minY + row * CGFloat(rows) / 2
        /// The baseline of a row. In the word's own line, the word's: that's by the size of its type, not of
        /// the notes', and on a whole pixel, as the page's own is.
        func baseline(_ r: Int) -> CGFloat {
            let middle = top - row * (CGFloat(r) + 0.5)
            return big ? middle - n * 0.36 : ((middle - size * 0.385 + frame.minY) * 2).rounded() / 2 - frame.minY
        }
        for (k, i) in shown.enumerated() {
            let reading = others[i], entry = Entry.word(i + 1), picked = i + 1 == chosen
            let left = origin + starts[k % per], base = baseline(k / per)
            notes.marks.append(.init(text: reading.label, at: CGPoint(x: left, y: base + n * 0.36), font: digits, strength: picked ? 0.95 : 0.6, other: reading.other || reading.seconded, entry: entry))
            notes.marks.append(.init(text: texts[i], at: CGPoint(x: left + slot, y: base), font: picked ? strong : words, strength: picked ? 1 : 0.64, other: reading.other, entry: entry))
            notes.zones.append((NSRect(x: left - gap / 2, y: base - n * 0.4, width: widths[i] + gap, height: row), entry))
        }
        var at = origin + wide - (back ? n * 0.7 : 0) - (on ? n * 0.7 : 0)
        let base = baseline(rows - 1)
        // (Each only where there is somewhere to go: an arrow that does nothing is only something to read.)
        for (sign, able, way) in [("‹", back, -1), ("›", on, 1)] where able {
            notes.marks.append(.init(text: sign, at: CGPoint(x: at, y: base), font: words, strength: 0.42, entry: .page(way)))
            notes.zones.append((NSRect(x: at - n * 0.25, y: base - n * 0.4, width: n * 0.8, height: row), .page(way)))
            at += n * 0.7
        }
        // Beside the word on an empty line only what lies under the words is cleared, softly: whatever else
        // is there (a button, a border) is left as whole as can be.
        let all = NSRect(origin: .zero, size: frame.size)
        notes.grounds = soft == 0 ? [all] : shown.indices.map { k in
            NSRect(x: origin + starts[k % per] - 5, y: top - row * CGFloat(k / per + 1), width: widths[shown[k]] + 10, height: row).intersection(all)
        }
        return notes
    }

    private static func column(_ widths: [CGFloat], _ c: Int, _ per: Int, _ slot: CGFloat, _ n: CGFloat) -> CGFloat {
        max(slot + n * 2, widths.enumerated().filter { $0.offset % per == c }.map(\.element).max() ?? 0)
    }

    private static func gridWidth(_ widths: [CGFloat], _ slot: CGFloat, _ gap: CGFloat, _ n: CGFloat) -> CGFloat {
        let per = min(3, widths.count)
        return (0..<per).reduce(0) { $0 + column(widths, $1, per, slot, n) + gap } + n
    }
}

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
