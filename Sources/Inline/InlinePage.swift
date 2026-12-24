import AppKit
import Observation
import SwiftUI

/// What stands on the page, and what was last done to it. (How the others are laid out is worked out by the
/// view as it draws, and isn't news to anyone.)
@MainActor
@Observable
final class InlineSheet {
    @ObservationIgnored fileprivate(set) var practice = InlinePractice()
    /// Goes up with every change.
    private(set) var turn = 0
    private(set) var said: String?
    @ObservationIgnored private var fresh: Task<Void, Never>?

    /// - `rest`: how long the word stays written before it's begun again.
    func press(_ sym: Int32, ink: LumaInk, rest: Double = 1.6) {
        guard let said = practice.press(sym, ink: ink) else { return }
        fresh?.cancel()
        self.said = said
        turn += 1
        guard practice.written != nil else { return }
        fresh = Task { [weak self] in
            try? await Task.sleep(for: .seconds(rest))
            guard !Task.isCancelled else { return }
            self?.practice.again()
            self?.turn += 1
        }
    }
}

/// A line of a page with 描红 at work in it, for Settings. The word, and what stands beside it, are placed
/// and drawn as on a real page; only the page is this view's own.
@MainActor
final class InlinePageView: NSView {
    var side = PageLayers.Side.light { didSet { if side != oldValue { needsDisplay = true } } }
    var ink = LumaInk.red { didSet { if ink != oldValue { needsDisplay = true } } }
    let sheet: InlineSheet
    private var practice: InlinePractice { sheet.practice }
    /// It takes keys and clicks (else it's only to look at, and a click writes the word).
    var plays = false
    var press: ((Int32) -> Void)?

    private let size: CGFloat = 17, margin: CGFloat = 18
    private var notes: InlineNotes?, pointed: InlineNotes.Entry?
    /// How much of the word has turned black, from its left.
    private var dried: CGFloat = 0
    private var blink: Timer?, caretShows = true
    private lazy var clock = FrameClock(view: self)

    init(_ sheet: InlineSheet) {
        self.sheet = sheet
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Drawing

    private var middle: CGFloat { (bounds.midY).rounded() }
    private func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size)]).width }

    override func draw(_ dirtyRect: NSRect) {
        let dark = side == .dark, font = NSFont.systemFont(ofSize: size)
        (dark ? NSColor(srgbRed: 0.117, green: 0.117, blue: 0.125, alpha: 1) : .white).setFill()
        bounds.fill()
        let page = dark ? NSColor(white: 0.88, alpha: 1) : NSColor(white: 0.1, alpha: 1), colour = NSColor(cgColor: ink.hue.color(side, sure: 1)) ?? page
        let base = ((middle - size * 0.385) * 2).rounded() / 2
        func write(_ text: String, at x: CGFloat, _ color: NSColor) {
            (text as NSString).draw(at: CGPoint(x: x, y: base + font.descender), withAttributes: [.font: font, .foregroundColor: color])
        }
        let start = margin + width(InlinePractice.before), end = start + width(practice.line)
        write(InlinePractice.before, at: margin, page)
        write(practice.line, at: start, practice.written == nil ? colour : page)
        if practice.written != nil, dried < 1 {
            NSGraphicsContext.saveGraphicsState()
            NSRect(x: start + (end - start) * dried, y: 0, width: end - start, height: bounds.height).clip()
            write(practice.line, at: start, colour)
            NSGraphicsContext.restoreGraphicsState()
        }
        if plays, window?.firstResponder === self, caretShows {
            NSColor.controlAccentColor.setFill()
            let at = practice.caret.map { start + width(String(InlinePractice.letters.prefix($0))) } ?? end
            NSBezierPath(roundedRect: NSRect(x: at + 0.5, y: middle - 11, width: 2, height: 22), xRadius: 1, yRadius: 1).fill()
        }
        guard let notes else { return }
        NSGraphicsContext.saveGraphicsState()
        let move = NSAffineTransform()
        move.translateX(by: notes.frame.minX, yBy: notes.frame.minY)
        move.concat()
        notes.draw(side, hue: ink.hue, pointed: pointed)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func arrange() {
        guard bounds.width > 100 else { return }
        let start = margin + width(InlinePractice.before)
        let place = InlineNotes.Place(end: NSRect(x: start, y: middle - 12, width: width(practice.line), height: 24), lineStart: start, size: size, alone: true,
                                      room: bounds.insetBy(dx: -40, dy: -80), edge: bounds.maxX - margin)
        notes = sheet.practice.notes(at: place) { _ in }
        needsDisplay = true
    }

    private var seen = -1, wrote = false

    /// The sheet has changed.
    func refresh() {
        guard sheet.turn != seen else { return }
        seen = sheet.turn
        arrange()
        caretShows = true
        defer { wrote = practice.written != nil }
        guard practice.written != nil, !wrote else { return }
        dried = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : 0
        clock.run("dry") { [weak self] elapsed in
            guard let self else { return false }
            self.dried = min(1, CGFloat(elapsed / 0.12))
            self.needsDisplay = true
            return self.dried < 1
        }
        // (If the display never steps it, it still ends.)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.dried = 1
            self?.needsDisplay = true
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        arrange()
    }

    // MARK: Keys and clicks

    override var acceptsFirstResponder: Bool { plays }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func becomeFirstResponder() -> Bool {
        blink?.invalidate()
        let timer = Timer(timeInterval: 0.53, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.caretShows.toggle()
                self?.needsDisplay = true
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        (blink, caretShows, needsDisplay) = (timer, true, true)
        return true
    }

    override func resignFirstResponder() -> Bool {
        blink?.invalidate()
        (blink, needsDisplay) = (nil, true)
        return true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { blink?.invalidate() }
    }

    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift])
        guard plays, plain, let sym = KeyMap.keysym(for: event), sym == Key.enter || sym == Key.escape || practice.choices.act(sym) != nil else { return super.keyDown(with: event) }
        press?(sym)
    }

    override func mouseDown(with event: NSEvent) {
        guard plays else { press?(Key.space); return }
        window?.makeFirstResponder(self)
        switch zone(event) {
        case .word(let text):
            if let reading = practice.choices.sight.first(where: { $0.text == text }), let number = practice.choices.number(of: reading) { press?(0x30 + Int32(number)) }
        case .look(let way): press?(way > 0 ? Key.down : Key.up)
        case nil: break
        }
    }

    private func zone(_ event: NSEvent) -> InlineNotes.Entry? {
        let at = convert(event.locationInWindow, from: nil)
        return notes.flatMap { notes in notes.zones.first { $0.rect.offsetBy(dx: notes.frame.minX, dy: notes.frame.minY).contains(at) }?.entry }
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        if plays { addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp, .inVisibleRect], owner: self)) }
        super.updateTrackingAreas()
    }

    override func mouseMoved(with event: NSEvent) { point(at: zone(event)) }
    override func mouseExited(with event: NSEvent) { point(at: nil) }
    private func point(at entry: InlineNotes.Entry?) {
        guard entry != pointed else { return }
        pointed = entry
        needsDisplay = true
    }

    override func resetCursorRects() { if plays { addCursorRect(bounds, cursor: .arrow) } }
}

struct InlinePage: NSViewRepresentable {
    let sheet: InlineSheet, side: PageLayers.Side, ink: LumaInk
    var plays = false

    func makeNSView(context: Context) -> InlinePageView {
        let view = InlinePageView(sheet)
        view.plays = plays
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.image)
        return view
    }

    func updateNSView(_ view: InlinePageView, context: Context) {
        _ = sheet.turn
        (view.side, view.ink) = (side, ink)
        view.press = { [sheet] in sheet.press($0, ink: ink) }
        view.setAccessibilityLabel(InlinePractice.before + sheet.practice.line)
        view.refresh()
    }
}
