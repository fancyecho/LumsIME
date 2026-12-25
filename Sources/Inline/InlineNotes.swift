import AppKit

/// The strip beside the word: the letters being typed, the other readings, or a sign, with where each part
/// goes. Worked out apart from any window, so it can be tested.
///
/// The readings are notes in a margin, not a list to get through. Only as many as can be taken in at a
/// glance stand there at a time, each whole and all inside the field; the rest wait for a key.
struct InlineNotes: Equatable {
    enum Kind: Equatable { case letters, readings, sign }
    /// What can be clicked: a reading, or the way to the next few or those before.
    enum Entry: Equatable { case word(String), look(Int) }
    /// In what a note is written: the page's own ink, 描红's, or the other of the two. The model's have no
    /// sign of their own, only that other ink, as each reader of a book printed in two colours has theirs.
    enum Pen: Equatable { case page, own, other }

    struct Mark {
        /// What's written, or an arrow drawn: ⌄ and ⌃, for the keys that do the same.
        enum What: Equatable { case text(String), arrow(Int) }
        var what: What
        var at: CGPoint  // the left end of its baseline; of an arrow, its middle
        var font: NSFont
        var strength: Double
        var ink = Pen.page
        /// What it belongs to, for the pointer.
        var entry: Entry?

        var text: String? { if case .text(let text) = what { text } else { nil } }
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
        draw(side, hue: hue, pointed: pointed)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    /// Draws the marks as `side` has them, from the strip's own corner.
    func draw(_ side: PageLayers.Side, hue: PageLayers.Hue, pointed: Entry? = nil) {
        for mark in marks {
            let color = Self.color(mark.ink, side, hue, mark.entry != nil && mark.entry == pointed ? 1 : mark.strength)
            switch mark.what {
            case .text(let text):
                (text as NSString).draw(at: CGPoint(x: mark.at.x, y: mark.at.y + mark.font.descender), withAttributes: [.font: mark.font, .foregroundColor: color])
            case .arrow(let way):
                let w = mark.font.pointSize * 0.23, h = w * 0.92 * CGFloat(way), path = NSBezierPath()
                path.move(to: CGPoint(x: mark.at.x - w, y: mark.at.y + h / 2))
                path.line(to: CGPoint(x: mark.at.x, y: mark.at.y - h / 2))
                path.line(to: CGPoint(x: mark.at.x + w, y: mark.at.y + h / 2))
                path.lineWidth = max(1.1, mark.font.pointSize * 0.085)
                (path.lineCapStyle, path.lineJoinStyle) = (.round, .round)
                color.setStroke()
                path.stroke()
            }
        }
    }

    private static func color(_ ink: Pen, _ side: PageLayers.Side, _ hue: PageLayers.Hue, _ strength: Double) -> NSColor {
        if ink != .page, let color = NSColor(cgColor: (ink == .own ? hue : hue.other).color(side, sure: 1)) { return color.withAlphaComponent(min(1, strength * 1.3)) }
        return side == .light ? NSColor(srgbRed: 0.11, green: 0.11, blue: 0.1, alpha: strength)
            : NSColor(srgbRed: 0.96, green: 0.94, blue: 0.91, alpha: min(1, strength * 1.12))
    }

    /// The letters of the syllable being typed, small, just after the caret.
    static func letters(_ text: String, beside end: NSRect, size: CGFloat) -> InlineNotes {
        beside(end, size, text, .letters, font: .systemFont(ofSize: min(24, max(11, (size * 0.66).rounded()))), strength: 0.5, ink: .page)
    }

    /// Something about Luma itself, for a moment: which mode it is now, in the ink that it writes in (中 is
    /// written in 描红's, A straight in the page's own), or that it isn't ready yet.
    static func sign(_ text: String, ink: Pen, beside end: NSRect, size: CGFloat) -> InlineNotes {
        beside(end, size, text, .sign, font: .systemFont(ofSize: min(28, max(12, (size * 0.86).rounded())), weight: .medium), strength: ink == .page ? 0.72 : 1, ink: ink)
    }

    private static func beside(_ end: NSRect, _ size: CGFloat, _ text: String, _ kind: Kind, font: NSFont, strength: Double, ink: Pen) -> InlineNotes {
        let width = ceil((text as NSString).size(withAttributes: [.font: font]).width), gap = max(6, size * 0.34)
        let frame = NSRect(x: end.maxX + 3, y: end.minY, width: gap + width + 14, height: end.height).integral
        let base = end.midY - frame.minY - size * 0.36
        return InlineNotes(kind: kind, frame: frame, fade: 6, grounds: [NSRect(origin: .zero, size: frame.size)],
                           marks: [.init(what: .text(text), at: CGPoint(x: gap, y: base), font: font, strength: strength, ink: ink)], key: text)
    }

    // MARK: - The other readings

    /// How a reading is written beside `lead`. A long one that says nearly the same shows only where it
    /// differs, with a character before to place it by: that's what there is to choose, and to look for
    /// it in two whole sentences is work.
    static func brief(_ text: String, beside lead: String) -> String {
        let a = Array(text), b = a == Array(lead) ? [] : Array(lead)
        let same = zip(a, b).prefix { $0 == $1 }.count
        if b.count >= 4, same == b.count, a.count > b.count { return "⋯" + String(a[same...]) }  // it goes on
        if a.count > 5, a.count == b.count, same >= 3 {
            let tail = zip(a.reversed(), b.reversed()).prefix { $0 == $1 }.count
            let to = tail > 2 ? a.count - tail + 1 : a.count
            return "⋯" + String(a[(same - 1)..<to]) + (to < a.count ? "⋯" : "")
        }
        return a.count > 8 ? String(a.prefix(4)) + "⋯" + String(a.suffix(2)) : text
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

    /// What has been settled about where they stand, for as long as they're about the same input: nothing in
    /// sight moves because something else has changed.
    struct Stand {
        /// Beside the word; once under it, under it.
        var beside: Bool?
        /// They keep clear of the longest word there has been: a shorter one tried doesn't draw them in.
        var from: CGFloat = -.infinity
        /// How far each row has reached. What comes after it stays there.
        var reach: [Int: CGFloat] = [:]
    }

    /// The other readings. In the word's own line when there's room there, at the text's own size; beside
    /// very large type in two rows, together exactly as tall as it. Otherwise in the next line's place, or
    /// the one above when the window ends there.
    static func readings(_ choices: inout InlineChoices, _ stand: inout Stand, at place: Place, pick: @escaping (Entry) -> Void) -> InlineNotes? {
        let (end, size, room) = (place.end, place.size, place.room), lead = choices.lead.text
        let big = size >= 34
        // (Beside a heading they're notes all the same: they don't grow with it all the way.)
        let n: CGFloat = big ? floor((size - 2) / 2) : max(14, min((min(size * 0.96, 19 + max(0, size - 20) * 0.3)).rounded(), max(14, end.height - 2)))
        let words = NSFont.systemFont(ofSize: n), strong = NSFont.systemFont(ofSize: n, weight: .semibold)
        let digits = NSFont.monospacedDigitSystemFont(ofSize: max(9.5, (n * 0.58).rounded()), weight: .medium)
        let slot = digits.pointSize * 0.66 + 3, gap = n, turning = n * 1.1
        func width(_ reading: InlineChoices.Reading) -> CGFloat {
            slot + ceil((brief(reading.text, beside: lead) as NSString).size(withAttributes: [.font: strong]).width)
        }
        /// How wide a row of them is; beside big type, in columns.
        func columns(_ row: [InlineChoices.Reading], _ per: Int) -> [CGFloat] {
            (0..<per).map { c in row.enumerated().filter { $0.offset % per == c }.map { width($0.element) }.max() ?? 0 }
        }

        // Beside the word, up to where the field ends. Not knowing where that is, half of what's left of the
        // window at most: a field ends well before it more often than not, with a button at its end.
        stand.from = max(stand.from, end.maxX + size * (big ? 0.62 : 1.3))
        let from = stand.from, known = place.edge.map { min($0, room.maxX - 12) }
        let beside = big ? room.maxX - 12 - from : known.map { min($0 - from, n * 24) } ?? min((room.maxX - 12 - from) * 0.5, n * 15.5)
        let under = min(room.width - 40, max(n * 20, 260))
        // (The model's reading is most likely as long as the word.)
        let reserve = slot + n * CGFloat(min(max(lead.count, 2), 5))
        if place.follows || stand.beside == false {
            stand.beside = false
        } else if choices.sight.isEmpty {
            // (One reading alone there would only be half an answer: under the word there's room for more.)
            let first = big ? columns(choices.coming(6), 3) : choices.coming(2).map(width)
            stand.beside = first.reduce(0, +) + gap * CGFloat(max(0, first.count - 1)) + (choices.rows.isEmpty && first.count < 2 ? 0 : turning) <= beside
        }
        let grid = big && stand.beside == true
        choices.lay(.init(room: grid ? .infinity : (stand.beside == true ? beside : under) - turning, gap: gap, most: grid ? 5 : 4, reserve: reserve, width: width))
        let shown = choices.sight, row = choices.row
        guard !shown.isEmpty else { return nil }

        let kept = choices.kept, per = grid ? min(3, shown.count + (kept == nil ? 0 : 1)) : shown.count + (kept == nil ? 0 : 1)
        var slots = columns(shown, per)
        if kept != nil, shown.count % per == per - 1 || !grid { slots[shown.count % per] = max(slots[shown.count % per], reserve) }
        let reach = max(stand.reach[row] ?? 0, slots.reduce(0, +) + gap * CGFloat(per - 1))
        stand.reach[row] = reach
        if stand.beside == true, reach > beside + 1 { stand.beside = false }  // (a longer word is being tried)
        let inLine = stand.beside == true, starts = slots.indices.map { c in slots[..<c].reduce(0) { $0 + $1 + gap } }
        let rows = (shown.count + per - 1) / per, apart = !inLine && place.next == nil
        let tall = big ? n * (inLine ? 1 : 1.4) + (inLine ? 2 : 0) : apart ? n * 1.4 : max(end.height, n * 1.12)
        let (back, on) = (choices.before, choices.after), wide = reach + (back || on ? turning : 0)

        let height = max(inLine ? end.height : 0, tall * CGFloat(rows))
        var x = from, mid = end.midY, soft: CGFloat = big && inLine ? 0 : 2.5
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
        let before: CGFloat = inLine ? x - end.maxX - 2.5 : max(12, n), beyond: CGFloat = inLine ? 26 : max(12, n)
        let frame = NSRect(x: x - before, y: mid - height / 2, width: before + wide + beyond, height: height).integral
        let word = choices.word.text, marked = choices.tried != nil || choices.apart
        var notes = InlineNotes(kind: .readings, frame: frame, fade: inLine ? 3 : before - 4, soft: soft, pick: pick,
                                key: shown.map { "\(choices.label(of: $0))\($0.text)\($0.isModels)\(choices.seconded($0))" }.joined(separator: " ")
                                    + "#\(marked ? word : "")\(kept ?? 0)\(back)\(on)\(choices.bestIsAfter)\(wide)")
        // Where the strip begins is rounded to whole points; what stands in it isn't moved by that.
        let origin = x - frame.minX, top = mid - frame.minY + tall * CGFloat(rows) / 2
        /// The baseline of a row. In a line of the page, that line's: it's by the size of its type, not of the
        /// notes', and on a whole pixel, as the page's own is.
        func baseline(_ r: Int) -> CGFloat {
            let middle = top - tall * (CGFloat(r) + 0.5)
            return big ? middle - n * 0.36 : ((middle - (apart ? n : size) * 0.385 + frame.minY) * 2).rounded() / 2 - frame.minY
        }
        func ground(_ k: Int, _ width: CGFloat) -> NSRect {
            NSRect(x: origin + starts[k % per] - 5, y: top - tall * CGFloat(k / per + 1), width: width + 10, height: tall)
        }
        for (k, reading) in shown.enumerated() {
            let entry = Entry.word(reading.text), picked = marked && reading.text == word
            let left = origin + starts[k % per], base = baseline(k / per)
            notes.marks.append(.init(what: .text(choices.label(of: reading)), at: CGPoint(x: left, y: base + n * 0.36), font: digits, strength: picked ? 0.95 : 0.6,
                                     ink: reading.isModels || choices.seconded(reading) ? .other : .page, entry: entry))
            notes.marks.append(.init(what: .text(brief(reading.text, beside: lead)), at: CGPoint(x: left + slot, y: base), font: picked ? strong : words, strength: picked ? 1 : 0.64,
                                     ink: reading.isModels ? .other : .page, entry: entry))
            notes.zones.append((NSRect(x: left - gap / 2, y: base - n * 0.4, width: width(reading) + gap, height: tall), entry))
            notes.grounds.append(ground(k, width(reading)))
        }
        if let kept {
            // The place the model's reading will come to, with its number: nothing else will move for it.
            let left = origin + starts[shown.count % per], base = baseline(shown.count / per)
            notes.marks.append(.init(what: .text(choices.labels[safe: kept - 1] ?? ""), at: CGPoint(x: left, y: base + n * 0.36), font: digits, strength: 0.3, ink: .other))
            notes.marks.append(.init(what: .text("⋯"), at: CGPoint(x: left + slot, y: base), font: words, strength: 0.3, ink: .other))
            notes.grounds.append(ground(shown.count, slot + n))
        }
        // An arrow each way there is somewhere to go: they're the ↓ and ↑ keys, one over the other as those are.
        let middle = (baseline(0) + baseline(rows - 1)) / 2 + n * 0.36, at = origin + reach + n * 0.75
        for (way, able) in [(1, on), (-1, back)] where able {
            let y = middle - (on && back ? CGFloat(way) * n * 0.24 : 0), ink: Pen = way > 0 && choices.bestIsAfter ? .other : .page
            notes.marks.append(.init(what: .arrow(way), at: CGPoint(x: at, y: y), font: words, strength: 0.45, ink: ink, entry: .look(way)))
            let half = NSRect(x: at - n * 0.6, y: middle - (way > 0 ? tall / 2 : 0), width: n * 1.2, height: tall / 2)
            notes.zones.append((on && back ? half : NSRect(x: half.minX, y: middle - tall / 2, width: half.width, height: tall), .look(way)))
        }
        // Beside the word on an empty line only what lies under the words is cleared, softly: whatever else
        // is there (a button, a border) is left as whole as can be.
        let all = NSRect(origin: .zero, size: frame.size)
        notes.grounds = soft == 0 ? [all] : notes.grounds.map { $0.intersection(all) }
        return notes
    }
}
