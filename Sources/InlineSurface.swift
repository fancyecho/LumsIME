import AppKit
import QuartzCore

/// Everything 描红 draws: the tint on the word in the page's line, the letters after the caret, and
/// the other readings when the hand rests. Two windows, both clear: one lies over the word and lets
/// every click through, the other holds the notes and takes clicks.
@MainActor
final class InlineSurface {
    static let shared = InlineSurface()

    /// The word being composed, and the one before it, which may still be drying as the next begins.
    private var ink = InlineWindow(clickable: false), wet = InlineWindow(clickable: false)
    private let side = InlineWindow(clickable: true)
    private weak var owner: AnyObject?

    /// A piece of the word on one line, and how sure it is.
    struct Tint: Equatable {
        var rect: NSRect
        var sure: Double
        /// Nothing stands here yet: the next character will.
        var ahead = false
        /// Its end, where the caret may lie over it (see PageLayers.tip), in whole pixels.
        var tip: ClosedRange<CGFloat>?
    }

    private init() {
        // Nothing of this belongs on another desktop.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let owner = self.owner else { return }
                self.clear(for: owner)
            }
        }
    }

    private var tints: [Tint] = []
    private var hue = PageLayers.Hue.red

    var isUp: Bool { ink.isVisible || side.isVisible }
    /// The word being composed has its colour on.
    var inked: Bool { ink.isVisible && !tints.isEmpty }

    // MARK: The word

    /// Colours `next`, on screen. What's already so stays untouched, so nothing flickers.
    func tint(_ next: [Tint], hue: PageLayers.Hue, for owner: AnyObject) {
        self.owner = owner
        guard next != tints || !ink.isVisible else { return }
        self.hue = hue
        tints = next
        guard let first = next.first else { return ink.leave() }
        let box = next.dropFirst().reduce(first.rect) { $0.union($1.rect) }.insetBy(dx: -4, dy: -6).integral
        ink.lay(box) { root in
            for tint in next {
                let r = tint.rect.offsetBy(dx: -box.minX, dy: -box.minY)
                // A little below the letters too: some apps draw their own line there, which reddens with them.
                let frame = CGRect(x: r.minX, y: r.minY - 2, width: max(1, (tint.tip?.lowerBound ?? tint.rect.maxX) - tint.rect.minX), height: r.height + 3)
                let tip = tint.tip.map { CGRect(x: $0.lowerBound - box.minX, y: frame.minY, width: $0.upperBound - $0.lowerBound, height: frame.height) }
                for layer in PageLayers.tint(frame, hue: hue, sure: tint.sure, line: !tint.ahead) + (tip.map { PageLayers.tip($0, hue: hue, sure: tint.sure) } ?? []) {
                    layer.setValue(layer.frame.minX + box.minX, forKey: "luma.x")
                    layer.setValue(tint.rect.midY, forKey: "luma.y")
                    root.addSublayer(layer)
                }
            }
        }
    }

    /// The word has been written: the colour runs off it from left to right, and what the page set is
    /// black. Nothing else happens; nothing waits for it.
    func write(quick: Bool, for owner: AnyObject) {
        guard self.owner === owner else { return }
        notes(nil, for: owner)
        guard ink.isVisible, let first = tints.first else { return }
        let words = tints.filter { !$0.ahead }.map(\.rect), all = words.dropFirst().reduce(words.first ?? first.rect) { $0.union($1) }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return clear(for: owner) }
        dry()
        swap(&ink, &wet)
        tints = []
        let page = wet
        // Line after line, as a hand goes: how far along the word each of its lines begins.
        let lines = Dictionary(grouping: words) { $0.midY.rounded() }.sorted { $0.key > $1.key }.map(\.value)
        var begins: [(y: CGFloat, x: CGFloat, passed: CGFloat)] = [], total: CGFloat = 0
        for line in lines {
            let left = line.map(\.minX).min()!, right = line.map(\.maxX).max()!
            begins.append((line[0].midY, left, total))
            total += right - left
        }
        let run = min(0.17, (quick ? 0.05 : 0.08) + 0.009 * Double(total / max(first.rect.height, 1))), soft = all.height * 0.5
        page.clock.run("write") { [weak page] elapsed in
            let front = CGFloat(elapsed / run) * (total + soft) - soft
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for layer in page?.root.sublayers ?? [] {
                guard let x = layer.value(forKey: "luma.x") as? CGFloat, let y = layer.value(forKey: "luma.y") as? CGFloat,
                      let line = begins.min(by: { abs($0.y - y) < abs($1.y - y) }) else { continue }
                PageLayers.wipe(layer, to: front - line.passed - (x - line.x), soft: soft)
            }
            CATransaction.commit()
            guard elapsed < run else {
                page?.leave()
                return false
            }
            return true
        }
        // If the display never steps it, it still ends.
        DispatchQueue.main.asyncAfter(deadline: .now() + run + 0.25) { [weak self] in
            guard let self, self.wet === page, page.clock.isRunning("write") else { return }
            self.dry()
        }
    }

    private func dry() {
        wet.clock.stop("write")
        wet.leave()
    }

    /// Takes everything down at once.
    func clear(for owner: AnyObject) {
        guard self.owner == nil || self.owner === owner else { return }
        dry()
        tints = []
        ink.leave()
        notes(nil, for: owner)
    }

    // MARK: Beside it

    private var shown: InlineNotes?

    /// The strip beside (or under) the word: the letters being typed, or the other readings. Each
    /// stands on the page's own paper, cleared for it. `rise` brings it in; otherwise it's just there.
    func notes(_ next: InlineNotes?, rise: Bool = false, for owner: AnyObject) {
        guard self.owner == nil || self.owner === owner else { return }
        guard next != shown || (next != nil && !side.isVisible) else { return }
        side.clock.stop("rise")
        let wasUp = side.isVisible && shown?.kind == next?.kind
        shown = next
        guard let next else { return side.leave() }
        self.owner = owner
        side.lay(next.frame) { root in
            PageLayers.paper(root.bounds, fade: next.fade).forEach(root.addSublayer)
            for way in PageLayers.Side.allCases {
                let text = CALayer()
                text.frame = root.bounds
                text.contentsScale = side.backingScaleFactor
                text.contents = next.image(way, scale: side.backingScaleFactor)
                text.mask = PageLayers.side(way, root.bounds)
                root.addSublayer(text)
            }
        }
        side.board.zones = next.zones
        side.board.pick = next.pick
        guard rise, !wasUp, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        // Layer by layer: a window faded as a whole is drawn apart from the page, and layers that work
        // on the page find nothing under them. The paper first, then the words up on it, so they're
        // never read through what was there.
        reveal(0)
        side.clock.run("rise") { [weak self] elapsed in
            guard let self, self.shown != nil else { return false }
            let t = min(1, elapsed / 0.24)
            self.reveal(1 - (1 - t) * (1 - t))
            return t < 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.shown != nil, self.side.clock.isRunning("rise") else { return }
            self.side.clock.stop("rise")
            self.reveal(1)
        }
    }

    private func reveal(_ k: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let layers = side.root.sublayers ?? [], words = PageLayers.Side.allCases.count
        for (i, layer) in layers.enumerated() {
            layer.opacity = Float(i < layers.count - words ? min(1, k * 2) : max(0, k * 2 - 1))
        }
        CATransaction.commit()
    }

    /// The windows, for tests to photograph.
    var windows: [NSWindow] { [side, ink, wet].filter(\.isVisible) }
}

/// A clear window laid exactly over a part of the page.
@MainActor
final class InlineWindow: NSPanel {
    let board = InlineBoard()
    var root: CALayer { board.layer! }
    private(set) lazy var clock = FrameClock(view: board)

    init(clickable: Bool) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        ignoresMouseEvents = !clickable
        animationBehavior = .none
        board.wantsLayer = true
        contentView = board
    }

    /// Moves to `frame` with new contents, all in one step.
    func lay(_ frame: NSRect, _ fill: (CALayer) -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        if self.frame != frame { setFrame(frame, display: false) }
        board.frame = NSRect(origin: .zero, size: frame.size)
        fill(root)
        CATransaction.commit()
        alphaValue = 1
        if !isVisible { orderFrontRegardless() }
    }

    func leave() {
        guard isVisible else { return }
        orderOut(nil)
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        board.zones = []
        board.pick = nil
    }
}

final class InlineBoard: NSView {
    /// What can be clicked, and which entry (or, below zero, which way to turn the page) it is.
    var zones: [(rect: NSRect, entry: InlineNotes.Entry)] = []
    var pick: ((InlineNotes.Entry) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { zones.contains { $0.rect.contains(point) } ? self : nil }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let zone = zones.first(where: { $0.rect.contains(point) }) { pick?(zone.entry) }
    }
}

/// The strip beside the word: what it says and where each part of it goes. Worked out apart from any
/// window, so it can be tested.
struct InlineNotes: Equatable {
    enum Kind: Equatable { case letters, readings }
    enum Entry: Equatable { case word(Int), page(Int) }

    struct Mark {
        var text: String
        var at: CGPoint  // the left end of its baseline
        var font: NSFont
        var strength: Double
    }

    let kind: Kind
    let frame: NSRect
    var fade: CGFloat = 14
    var marks: [Mark] = []
    var zones: [(rect: NSRect, entry: Entry)] = []
    var pick: ((Entry) -> Void)?
    /// What it shows, to tell one strip from the next.
    let key: String

    static func == (a: InlineNotes, b: InlineNotes) -> Bool { a.kind == b.kind && a.frame == b.frame && a.key == b.key }

    func image(_ side: PageLayers.Side, scale: CGFloat) -> CGImage? {
        let size = CGSize(width: frame.width * scale, height: frame.height * scale)
        guard size.width >= 1, size.height >= 1,
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        for mark in marks {
            let color = side == .light ? NSColor(srgbRed: 0.11, green: 0.11, blue: 0.1, alpha: mark.strength)
                : NSColor(srgbRed: 0.96, green: 0.94, blue: 0.91, alpha: min(1, mark.strength * 1.12))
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
        return InlineNotes(kind: .letters, frame: frame, fade: 6, marks: [.init(text: text, at: CGPoint(x: gap, y: base), font: font, strength: 0.5)], key: text)
    }

    struct Reading: Equatable {
        var text: String
        var label: String
        var ai = false
    }

    /// The other readings. In the word's own line when there's room, at the text's own size; beside
    /// very large type in two rows, together exactly as tall as it. Otherwise in the next line's
    /// place, or the one above when the window ends there.
    ///
    /// - `room`: the part of the screen the page is in. `follows`: writing goes on after the caret;
    ///   `alone`: there's none anywhere after it; `next`: where the next line of it stands.
    static func readings(_ list: [Reading], chosen: Int, more: (back: Bool, on: Bool), end: NSRect, lineStart: CGFloat, size: CGFloat,
                         follows: Bool, alone: Bool = false, next: NSRect? = nil, room: NSRect, pick: @escaping (Entry) -> Void) -> InlineNotes? {
        let others = list.enumerated().dropFirst().map { ($0.offset, $0.element) }
        guard !others.isEmpty else { return nil }
        let big = size >= 34
        let n: CGFloat = big ? floor((size - 2) / 2) : max(14, min((size * 0.96).rounded(), max(14, end.height - 2)))
        let words = NSFont.systemFont(ofSize: n), strong = NSFont.systemFont(ofSize: n, weight: .semibold)
        let digits = NSFont.monospacedDigitSystemFont(ofSize: max(9.5, (n * 0.58).rounded()), weight: .medium)
        let slot = digits.pointSize * 0.66 + 3, gap = n, row = big ? n + 2 : max(end.height, n * 1.12)
        func brief(_ r: Reading) -> String { (r.ai ? "✦" : "") + (r.text.count > 8 ? r.text.prefix(7) + "…" : r.text) }

        // As many rows as it takes: one, or two beside big type or in a narrow window.
        let arrows = more.back || more.on ? n * 1.9 : 0
        var per = big ? min(3, others.count) : others.count
        // (In rows, words line up in columns two characters wide at least. In one row each takes its own
        // width, so the space between any two is the same.)
        func width(_ text: String) -> CGFloat { max(per < others.count ? n * 2 : 0, ceil((text as NSString).size(withAttributes: [.font: strong]).width)) }
        func columns() -> [CGFloat] { (0..<per).map { c in others.enumerated().filter { $0.offset % per == c }.map { width(brief($0.element.1)) }.max() ?? 0 } }
        func total() -> CGFloat { columns().reduce(0) { $0 + slot + $1 + gap } - gap + arrows }
        while total() > room.width - 40, per > 2 { per = (per + 1) / 2 }
        let rows = (others.count + per - 1) / per, cols = columns(), wide = total()

        var x = end.maxX + size * (big ? 0.62 : 1.3), mid = end.midY
        let beside = !follows && x + wide <= room.maxX - 12 && (big || rows == 1)
        let height = big ? max(end.height, row * CGFloat(rows)) : row * CGFloat(rows)
        if !beside {
            x = max(room.minX + 14, min(lineStart - slot, room.maxX - 14 - wide))
            // The next line's place exactly, if there's writing there; clear of the word's own line, and the
            // edge of the field it may be in, if there isn't.
            mid = end.minY - height / 2 - (alone ? end.height * 0.6 : 0)
            if let next, rows == 1, end.midY - next.midY < end.height * 3 { mid = next.midY }
            if mid - height / 2 < room.minY + 2 { mid = end.maxY + height / 2 }
        }
        let lead: CGFloat = beside ? x - end.maxX - 2.5 : 26, trail: CGFloat = 26
        let frame = NSRect(x: x - lead, y: mid - height / 2, width: lead + wide + trail, height: height).integral
        var notes = InlineNotes(kind: .readings, frame: frame, fade: beside ? 3 : 24, pick: pick,
                                key: others.map { "\($0.1.label)\($0.1.text)" }.joined(separator: " ") + "#\(chosen)\(more.back)\(more.on)")
        var starts: [CGFloat] = [], at = x - frame.minX
        for c in cols { starts.append(at); at += slot + c + gap }
        let top = frame.height / 2 + row * CGFloat(rows) / 2
        for (k, (entry, reading)) in others.enumerated() {
            let on = entry == chosen, left = starts[k % per], base = top - row * CGFloat(k / per) - row / 2 - n * 0.36, text = brief(reading)
            notes.marks.append(.init(text: reading.label, at: CGPoint(x: left, y: base + n * 0.36), font: digits, strength: on ? 0.95 : 0.6))
            notes.marks.append(.init(text: text, at: CGPoint(x: left + slot, y: base), font: on ? strong : words, strength: on ? 1 : 0.64))
            notes.zones.append((NSRect(x: left - 4, y: base - n * 0.4, width: slot + width(text) + 8, height: row), .word(entry)))
        }
        if arrows > 0 {
            let base = top - row * CGFloat(rows - 1) - row / 2 - n * 0.36
            for (sign, able, way, dx) in [("‹", more.back, -1, 0.0), ("›", more.on, 1, n * 0.85)] {
                let left = at - gap * 0.45 + dx
                notes.marks.append(.init(text: sign, at: CGPoint(x: left, y: base), font: words, strength: able ? 0.6 : 0.2))
                if able { notes.zones.append((NSRect(x: left - 4, y: base - n * 0.4, width: n * 0.8, height: row), .page(way))) }
            }
        }
        return notes
    }
}
