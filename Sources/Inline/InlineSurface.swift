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
        /// The page draws a line of its own along the bottom of it, which isn't wanted.
        var lined = false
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
    /// The other readings stand beside it.
    var noted: Bool { side.isVisible && shown?.kind == .readings }
    /// They stand in the word's own line.
    var beside: Bool { noted && ink.isVisible && abs(side.frame.midY - ink.frame.midY) < ink.frame.height / 2 }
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
                if tint.lined { PageLayers.unlined(CGRect(x: r.minX - 0.5, y: r.minY - 0.5, width: r.width + 2, height: 2.5)).forEach(root.addSublayer) }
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
        let scale = side.backingScaleFactor, hue = LumaSettings.ink.hue
        var words: [(PageLayers.Side, CALayer)] = []
        side.lay(next.frame) { root in
            for ground in next.grounds { PageLayers.paper(ground, fade: next.fade, soft: next.soft).forEach(root.addSublayer) }
            for way in PageLayers.Side.allCases {
                let text = CALayer()
                text.frame = root.bounds
                text.contentsScale = scale
                text.contents = next.image(way, hue: hue, scale: scale)
                text.mask = PageLayers.side(way, root.bounds)
                root.addSublayer(text)
                words.append((way, text))
            }
        }
        side.board.zones = next.zones
        side.board.pick = next.pick
        side.board.point = { entry in
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (way, text) in words { text.contents = next.image(way, hue: hue, scale: scale, pointed: entry) }
            CATransaction.commit()
        }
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

    /// A sign at the caret, unless something is being composed elsewhere.
    func sign(_ sign: InlineNotes, for owner: AnyObject) -> Bool {
        guard !ink.isVisible, !side.isVisible || shown?.kind == .sign else { return false }
        self.owner = owner
        notes(sign, rise: true, for: owner)
        return true
    }

    func unsign(for owner: AnyObject) {
        if shown?.kind == .sign { notes(nil, for: owner) }
    }

    /// As if the pointer were on `entry`, for a check to photograph.
    func point(at entry: InlineNotes.Entry?) { side.board.point?(entry) }

    private func reveal(_ k: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let layers = side.root.sublayers ?? [], words = PageLayers.Side.allCases.count
        for (i, layer) in layers.enumerated() {
            layer.opacity = Float(i < layers.count - words ? min(1, k * 2) : max(0, k * 2 - 1))
        }
        CATransaction.commit()
    }

    /// As if `entry` had been clicked.
    func pick(_ entry: InlineNotes.Entry) { side.board.pick?(entry) }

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
        (board.pick, board.point) = (nil, nil)
    }
}

final class InlineBoard: NSView {
    /// What can be clicked, and what it stands for.
    var zones: [(rect: NSRect, entry: InlineNotes.Entry)] = []
    var pick: ((InlineNotes.Entry) -> Void)?
    /// The pointer has come to an entry, or left them all.
    var point: ((InlineNotes.Entry?) -> Void)?
    private var pointed: InlineNotes.Entry?

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        super.updateTrackingAreas()
    }

    private func follow(_ event: NSEvent?) {
        let at = event.map { convert($0.locationInWindow, from: nil) }
        let now = at.flatMap { at in zones.first { $0.rect.contains(at) }?.entry }
        guard now != pointed else { return }
        pointed = now
        point?(now)
        // (Over the page it's the page's I-beam; these are for clicking.)
        if now != nil { NSCursor.arrow.set() }
    }

    override func mouseMoved(with event: NSEvent) { follow(event) }
    override func mouseExited(with event: NSEvent) { follow(nil) }

    private var rolled = 0.0, rolledAt = 0.0

    /// Scrolled over, the others go by, a few at each push.
    override func scrollWheel(with event: NSEvent) {
        let now = CACurrentMediaTime()
        guard event.momentumPhase.isEmpty, now - rolledAt > 0.22 else { return }
        if event.phase == .began { rolled = 0 }
        rolled += event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 16
        guard abs(rolled) > 14 else { return }
        pick?(.look(rolled < 0 ? 1 : -1))
        (rolled, rolledAt) = (0, now)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { zones.contains { $0.rect.contains(point) } ? self : nil }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let zone = zones.first(where: { $0.rect.contains(point) }) { pick?(zone.entry) }
    }
}
