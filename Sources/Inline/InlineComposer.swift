import AppKit

/// Composes one word at a time in the page's own line.
///
/// It never assumes that the page did what it was asked. After every change it asks where the text
/// is and draws only what the answers bear out; if a field can't show the word, or won't say where
/// it is, `refused` hands that word to the candidate bar, before anything has been drawn wrong.
@MainActor
final class InlineComposer {
    /// The field can't carry 描红: the word goes on in the candidate bar.
    var refused: ((InlineRefusal) -> Void)?
    /// The hand has rested: read the state again and call `show` with it.
    var restated: (() -> Void)?

    private weak var sink: TextSink?
    private var reader = InlineReader()
    private var text = "", line = InlineLine()
    /// What there is to choose from, nil when there's nothing. Its rows are laid out as they're drawn.
    private(set) var choices: InlineChoices?
    private var stand = InlineNotes.Stand()
    private var pick: ((InlineNotes.Entry) -> Void)?
    /// Where the caret was before the word began, and the window it was in.
    private var start: NSRect?, window: PageWindow?
    private var geometry: InlineGeometry?, em: CGFloat?
    /// What there is to show has changed since it was last drawn. (Where the text can't be foreseen, as when
    /// it's centred, it's drawn once the field has answered, even if that's what it answered before.)
    private var undrawn = false
    /// The field has shown at least once in this word that it can do it.
    private var proven = false
    private var size: CGFloat?

    /// What was seen of the type here, by the app and the height of its caret.
    private var app = ""
    private static var known: [String: Seen] = [:]
    private struct Seen { var em: CGFloat, height: CGFloat, drop: CGFloat }
    /// The word's first character isn't where the caret was: the text slides or is centred, so where it
    /// goes next can't be foreseen.
    private var slides = false
    /// The last place told for the first character, while the answers don't add up.
    private var claim: NSRect?

    private var asking: DispatchWorkItem?, resting: DispatchWorkItem?, releasing: DispatchWorkItem?
    /// The field is one line, and full: its text slides left under a caret that stays put.
    private var full = false
    /// Where the word first ended, and how wide it was, to tell that by.
    private var first: (end: NSRect, width: CGFloat)?
    private var follow: Timer?, looks = 0
    /// The page has moved from under the word, when it was last seen to: its colour is off.
    private var moved = false, movedAt = 0.0
    /// The hand rests or is choosing: the other readings stand beside the word.
    private(set) var settled = false { didSet { if settled, !oldValue { settledAt = CACurrentMediaTime() } } }
    private var settledAt = 0.0
    /// They have only just come up: nobody has read them yet.
    var justSettled: Bool { settled && CACurrentMediaTime() - settledAt < 0.2 }
    private var lastKey = 0.0, gaps: [Double] = [0.15, 0.15, 0.15]
    private var monitor: Any?

    /// When a field is asked, from the moment its text is set: most set text on their next frame, some a
    /// few later. Until then the colour goes by what's known already.
    static let patience: [Double] = [0.016, 0.04, 0.09, 0.19]

    enum Cause { case type, delete, choose }

    /// A word is about to begin. `caret` is where, asked before anything is put in the line; nil when
    /// something has just been written, and the field can't have caught up.
    func begin(in sink: TextSink, app: String?, caret: NSRect?) {
        end(clearing: false)  // (the word before may still be drying)
        self.sink = sink
        self.app = app ?? ""
        reader.reset()
        (text, line, choices, stand) = ("", InlineLine(), nil, .init())
        (geometry, em, proven, settled, moved, size) = (nil, nil, false, false, false, nil)
        (full, first, slides, claim) = (false, nil, false, nil)
        start = caret.flatMap { $0.height > 0 && $0.origin != .zero ? $0 : nil }
        window = start.flatMap { sink.pageWindow(at: CGPoint(x: $0.minX + 1, y: $0.midY)) }
    }

    /// Shows the state of the input: the word in the line, now; the rest once the hand rests.
    func show(_ st: RimeState, _ choices: InlineChoices?, cause: Cause, pick: @escaping (InlineNotes.Entry) -> Void) {
        guard sink != nil else { return }
        (self.pick, self.choices) = (pick, choices)
        if choices?.rows.isEmpty != false { stand = .init() }  // (about something else)
        let now = CACurrentMediaTime(), gap = now - lastKey, wasSettled = settled
        switch cause {
        case .choose:
            settled = true
        case .type, .delete:
            lastKey = now
            if cause == .type, gap < 0.6 { gaps = (gaps + [gap]).suffix(15) }
            // A slow hand: the other readings stay, and follow.
            settled = wasSettled && cause == .type && gap > 0.34 && InlineSurface.shared.isUp
        }
        read(st, holds: true)
        if !settled { InlineSurface.shared.notes(nil, for: self) }
        put()
        releasing?.cancel()
        if line.held {
            // The next letter should have come by now: this is the whole syllable, so show what Space writes.
            let release = DispatchWorkItem { [weak self] in
                self?.read(st, holds: false)
                self?.put()
            }
            releasing = release
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.hold(gaps), execute: release)
        }
        resting?.cancel()
        guard !settled else { return }
        let rest = DispatchWorkItem { [weak self] in self?.settle() }
        resting = rest
        DispatchQueue.main.asyncAfter(deadline: .now() + (cause == .delete ? 0.11 : Self.pause(gaps)), execute: rest)
    }

    /// There's something new to choose from, or a different part of it to show; the word is the same.
    func show(_ choices: InlineChoices) {
        self.choices = choices
        if settled { draw() }
    }

    /// The hand rests, or can't wait: the others come up beside the word.
    func settle() {
        guard !settled else { return }
        resting?.cancel()
        settled = true
        restated?()
    }

    private func read(_ st: RimeState, holds: Bool) {
        let word = choices?.word
        line = reader.read(st, lead: word?.text, whole: word?.isModels == true, settled: settled, holds: holds)
        text = line.text
        undrawn = true
    }

    /// Puts the line into the field, colours it where it must be, and asks where it is.
    private func put() {
        mark()
        foresee()
        again(0)
    }

    /// The hand rests when it waits clearly longer than it does between syllables.
    static func pause(_ gaps: [Double]) -> Double {
        let sorted = gaps.sorted(), slow = sorted[Int(Double(sorted.count) * 0.8)]
        return min(0.76, max(0.34, slow * 1.9))
    }

    /// How long what stood may be kept for a syllable still being typed: a little longer than this hand
    /// takes from one key to the next.
    static func hold(_ gaps: [Double]) -> Double { min(0.28, max(0.14, gaps.sorted()[gaps.count / 2] * 1.6)) }

    /// Colours the word where it must be, by the key before or the caret and the type seen here, so it
    /// isn't black until the field can be asked. A foreseen place that turns out wrong lasts a frame
    /// or two, and colour touches nothing but ink.
    private func foresee() {
        guard let sink, !moved, !full, !slides else { return }
        if let geometry {
            guard let next = geometry.foreseen(text, slack: sink.slack) else { return }
            self.geometry = next
        } else if let start, let seen = Self.known[key(start)] {
            geometry = .foreseen(text, at: start.minX, y: start.minY + seen.drop, height: seen.height, em: seen.em, slack: sink.slack)
        } else {
            return
        }
        draw()
    }

    private func key(_ caret: NSRect) -> String { "\(app) \(Int(caret.height.rounded()))" }

    /// Asks the field where the text is, again if it isn't ready, and draws by the answer.
    private func ask(_ attempt: Int) {
        asking = nil
        guard let sink else { return }
        let last = Self.patience.count - 1
        var answers = answers(of: sink)
        // It keeps to its word on where the text begins, longer or set again: so it begins there, and it
        // was the caret that was out of date.
        let place = answers.edges.first?.rect
        if let place, let claim, let caret = start, abs(place.minX - claim.minX) < 1, abs(place.minY - claim.minY) < 1, (0.6...1.7).contains(place.height / caret.height) {
            start = NSRect(x: place.minX, y: place.midY - caret.height / 2, width: caret.width, height: caret.height)
            answers.start = start
        }
        let verdict = InlineFit.judge(text, answers)
        LumaSettings.trace("ask \(attempt), \(text.utf16.count) long, began \(start ?? .zero), window \(window?.frame ?? .zero): \(Self.words(verdict))\n    \(sink.inventory(length: text.utf16.count))")
        switch verdict {
        case .success(let found) where stale(found) && attempt < last:
            again(attempt + 1)
        case .success where moved && CACurrentMediaTime() - movedAt < Self.calm:
            break  // (it's on the move again: this is where it was)
        case .success(let found):
            var fresh = found.runs != geometry?.runs || moved
            // More text than there was, and its end no further on. (Not told from a first answer, which
            // may be about the text a key ago.)
            let width = found.runs.reduce(0) { $0 + $1.rect.width }
            if let first {
                if found.source == .asked, !full, found.runs.count == 1, abs(found.end.midY - first.end.midY) < 2, width > first.width + found.em * 0.8,
                   found.end.maxX < first.end.maxX + found.em * 0.2 { (full, fresh) = (true, true) }
            } else {
                first = (found.end, width)
            }
            if found.source == .edges, let place, let caret = start, InlineFit.ahead(place, of: caret) { start?.origin.x = place.minX }
            geometry = found
            if found.sure, text.contains(where: \.isHan) { em = found.em }
            learn(found)
            if found.sure { proven = true }
            moved = false
            if fresh || undrawn { draw() }
            watch()
            // The first answer may still be about the text as it was a moment ago: look again.
            if attempt == 0 { again(1) }
        case .failure(let refusal):
            claim = place
            if attempt < last {
                if answers.kept { mark() }
                again(attempt + 1)
            } else {
                LumaSettings.debugLog("inline: \(refusal.why.rawValue)\(proven ? " (after working)" : "")")
                let refused = self.refused
                end(clearing: true)
                refused?(refusal.why)
            }
        }
    }

    private func answers(of sink: TextSink) -> InlineAnswers {
        var answers = sink.inlineAnswers(text, start: start, window: window?.frame)
        (answers.slack, answers.em) = (sink.slack, em ?? start.flatMap { Self.known[key($0)]?.em })
        if answers.em == nil, !answers.edges.isEmpty { answers.type = sink.fontSize() }
        return answers
    }

    private func mark() {
        guard let sink else { return }
        sink.setMarked(NSAttributedString(string: text, attributes: sink.plainAttributes()), caret: line.caret ?? text.utf16.count)
    }

    /// Remembers the type seen here, for the next word's first character; and where the line ends, when
    /// the word has gone over the end of it.
    private func learn(_ found: InlineGeometry) {
        if let window, found.sure, !full, found.source == .asked || found.source == .edges, let first = found.runs.first?.rect {
            if let second = found.runs.dropFirst().first?.rect, second.midY < first.midY, second.minX < first.maxX {
                InlineMargins.shared.learn(app: app, window: window.frame, left: second.minX, right: first.maxX, em: found.em)
            } else if let start, first.midY < start.midY - start.height * 0.6, first.minX < start.minX {
                InlineMargins.shared.learn(app: app, window: window.frame, left: first.minX, right: start.minX, em: found.em)
            }
        }
        guard let start, let line = found.runs.first?.rect, found.source != .travelled else { return }
        slides = abs(line.minX - start.minX) > 2.5
        guard found.sure, found.measured, !slides, abs(line.midY - start.midY) < start.height / 2, text.allSatisfy(\.isHan) else { return }
        if Self.known.count > 60 { Self.known = [:] }
        Self.known[key(start)] = Seen(em: found.em, height: line.height, drop: line.minY - start.minY)
    }

    private static func words(_ verdict: Result<InlineGeometry, InlineFit.Refused>) -> String {
        switch verdict {
        case .success(let g): return "\(g.source) \(g.runs.map(\.rect))"
        case .failure(let r): return r.why.rawValue
        }
    }

    /// The size of a character doesn't change within a word: if it seems to, the field was still
    /// speaking of the text as it was before this key.
    private func stale(_ found: InlineGeometry) -> Bool {
        guard let em, found.sure, text.contains(where: \.isHan) else { return false }
        return abs(found.em / em - 1) > 0.14
    }

    private func again(_ attempt: Int) {
        asking?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.ask(attempt) }
        asking = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience[attempt] - (attempt > 0 ? Self.patience[attempt - 1] : 0), execute: work)
    }

    private func draw() {
        guard let sink, let geometry else { return }
        undrawn = false
        // (Some fields only say where they are once something is being composed, or have been moved.)
        if window == nil { window = sink.pageWindow(at: CGPoint(x: geometry.end.minX + 1, y: geometry.end.midY)) }
        let surface = InlineSurface.shared, hue = LumaSettings.ink.hue
        let begins = line.fixed.utf16.count
        var tints: [InlineSurface.Tint] = [], at = begins
        for piece in line.pieces {
            let n = piece.text.utf16.count
            tints += geometry.rects(at..<(at + n), in: text).map { .init(rect: $0, sure: piece.sure, lined: sink.underlines) }
            at += n
        }
        tints = seen(tints, geometry)
        let after = sink.following()
        // On a line known to be empty from here on, the next character's place is coloured already, so
        // it's never black for the frame before Luma hears where it went. (Not over the caret itself.)
        if let last = tints.last?.rect {
            // (A stroke may run past its place, as in a full field, whose text is squeezed; unless that's
            // where the next character is.)
            let past: CGFloat = after == .writing || after == .tail ? 0 : 1
            tints[tints.count - 1].tip = ((last.maxX - 1) * 2).rounded(.down) / 2 ... ((last.maxX + past) * 2).rounded(past > 0 ? .up : .toNearestOrAwayFromZero) / 2
            if after.clear, line.caret == nil, !settled, !full {
                tints.append(.init(rect: NSRect(x: last.maxX + 3.5, y: last.minY, width: geometry.em * 1.1, height: last.height), sure: InlineReader.growing, ahead: true))
            }
        }
        surface.tint(tints, hue: hue, for: self)

        let size = typeSize(geometry), end = standing(geometry.end, size, as: geometry.runs.map(\.rect.height).min() ?? 0), room = (window?.frame ?? .infinite).intersection(screen(geometry.end))
        if settled, choices != nil {
            let lineStart = geometry.rects(begins..<text.utf16.count, in: text).last?.minX ?? geometry.end.minX
            LumaSettings.trace("notes: end \(end), line \(geometry.end), size \(size), em \(geometry.em)")
            let place = InlineNotes.Place(end: end, lineStart: lineStart, size: size, follows: after == .writing || after == .tail || full, alone: [.nothing, .tail, .unknown].contains(after),
                                          next: after == .writing || after == .newLine ? sink.nextLine() : nil, room: room,
                                          edge: window.flatMap { InlineMargins.shared.edge(app: app, window: $0.frame, x: end.maxX, em: geometry.em) })
            surface.notes(.readings(&choices!, &stand, at: place, pick: { [weak self] in self?.pick?($0) }), rise: true, for: self)
        } else if !line.letters.isEmpty, after.clear, !full, geometry.end.maxX + size * 3 < room.maxX {
            surface.notes(.letters(line.letters, beside: end, size: size), for: self)
        } else {
            surface.notes(nil, for: self)
        }
    }

    /// The part of the line the characters themselves stand in: with lines set far apart, a field gives
    /// the whole space of the line, and the characters are at its foot.
    /// (Of a word over two lines, some fields give the one as the characters' place and the other as the
    /// line's: `shortest` is the characters'.)
    private func standing(_ line: NSRect, _ size: CGFloat, as shortest: CGFloat) -> NSRect {
        if shortest > size, line.height > shortest * 1.15 { return NSRect(x: line.minX, y: line.minY, width: line.width, height: shortest) }
        // (1.19: from its top to its bottom, the system's type. It stands at the foot of a line made taller.)
        let own = size * 1.19
        return line.height > size * 1.6 ? NSRect(x: line.minX, y: line.minY, width: line.width, height: own) : line
    }

    /// Only what can be in sight. In a one-line field the text slides left once it's full: the caret
    /// stays where it is while the word's start moves off, maybe past the field's edge, over something
    /// that isn't the field. What's right of where the caret began is certainly inside, and so are a
    /// few characters before the caret: no field is narrower than that.
    private func seen(_ tints: [InlineSurface.Tint], _ geometry: InlineGeometry) -> [InlineSurface.Tint] {
        guard let start, let first = geometry.runs.first?.rect, abs(first.midY - start.midY) < start.height / 2, first.minX < start.minX - 1.5 else { return tints }
        let grown = first.width, slid = start.minX - first.minX
        guard slid > grown * 0.6 || first.maxX - start.minX < grown * 0.4 else { return tints }  // (centred text moves by half)
        full = true
        let edge = min(start.minX, geometry.end.maxX - geometry.em * 8)
        return tints.compactMap { tint in
            guard tint.rect.maxX > edge + 1 else { return nil }
            var tint = tint
            if tint.rect.minX < edge { tint.rect = NSRect(x: edge, y: tint.rect.minY, width: tint.rect.maxX - edge, height: tint.rect.height) }
            return tint
        }
    }

    /// The page's type size: as the field tells it, or from the size of its characters.
    private func typeSize(_ geometry: InlineGeometry) -> CGFloat {
        if size == nil { size = sink?.fontSize() ?? 0 }
        if let size, size > 5, abs(geometry.em / size - 1) < (geometry.measured ? 0.12 : 0.35) { return size }
        return min(geometry.em, geometry.height * 0.95)
    }

    private func screen(_ rect: NSRect) -> NSRect {
        let at = CGPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first { $0.frame.contains(at) }?.visibleFrame ?? .infinite
    }

    // MARK: Staying on the word

    /// How long the page has to have been still for the word to be coloured again.
    private static let calm = 0.1

    /// (The fields of a check are off screen: what the user scrolls meanwhile isn't theirs.)
    private static let listens = !CommandLine.arguments.contains("--inline-check")

    /// The colour lies in a window of its own, so when the page moves under it, it has to go at once: the
    /// moment something scrolls or is dragged, or the window is elsewhere; and by asking, a few times a
    /// second, for anything else.
    private func watch() {
        if monitor == nil, Self.listens {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel, .leftMouseDragged]) { [weak self] _ in
                MainActor.assumeIsolated { self?.pageMoved() }
            }
        }
        guard follow == nil else { return }
        let timer = Timer(timeInterval: 0.06, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        RunLoop.main.add(timer, forMode: .common)
        follow = timer
    }

    private func pageMoved() {
        guard let geometry else { return }
        movedAt = CACurrentMediaTime()
        guard !moved else { return }
        moved = true
        LumaSettings.trace("moved: known \(geometry.runs.map(\.rect)) \(geometry.source)")
        if geometry.source != .travelled { (start, first, claim) = (nil, nil, nil) }
        stand = .init()
        InlineSurface.shared.clear(for: self)
    }

    private func look() {
        guard let sink, let known = geometry else { return }
        if let was = window {
            let now = sink.pageFrame(of: was.id)
            if now != was.frame {
                window = now.map { PageWindow(id: was.id, frame: $0) }
                return pageMoved()
            }
        }
        looks += 1
        // (Known only from how far its caret had come, it can't be asked again: that has to do.)
        guard looks % 2 == 0, asking == nil, known.source != .travelled else { return }
        var answers = answers(of: sink)
        answers.start = nil
        guard !answers.kept else {
            // Its place can't be asked; after a move, set once more, it may tell.
            if moved, CACurrentMediaTime() - movedAt > Self.calm {
                mark()
                again(1)
            }
            return
        }
        guard case .success(let now) = InlineFit.judge(text, answers) else { return pageMoved() }
        if abs(now.end.minX - known.end.minX) > 0.8 || abs(now.end.minY - known.end.minY) > 0.8 {
            pageMoved()
            movedAt = CACurrentMediaTime()
            geometry = now
        } else if moved, CACurrentMediaTime() - movedAt > Self.calm {
            moved = false
            geometry = now
            draw()
        }
    }

    // MARK: The end of a word

    /// The word (or a part of it) has gone into the text: the ink goes over it.
    func written() {
        let quick = CACurrentMediaTime() - lastKey < max(0.17, gaps.sorted()[gaps.count / 2] * 1.35)
        stop()
        if geometry != nil, !moved { InlineSurface.shared.write(quick: quick, for: self) } else { InlineSurface.shared.clear(for: self) }
        geometry = nil
    }

    func end(clearing: Bool) {
        stop()
        if clearing { InlineSurface.shared.clear(for: self) }
        geometry = nil
    }

    var works: Bool { proven }

    // MARK: Signs

    private var signing: DispatchWorkItem?

    /// Writes something at the caret for a moment, in the page itself. Not where the caret can't be told,
    /// or stands in a place no caret would.
    func sign(_ text: String, ink: InlineNotes.Pen, at caret: NSRect, in sink: TextSink?, for seconds: Double = 0.9) -> Bool {
        guard caret.isOnScreen, (8...160).contains(caret.height) else { return false }
        let height = caret.height, told = sink?.fontSize() ?? 0, size = (height * 0.5...height).contains(told) ? told : height * 0.8
        signing?.cancel()
        guard InlineSurface.shared.sign(.sign(text, ink: ink, beside: caret, size: size), for: self) else { return false }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            InlineSurface.shared.unsign(for: self)
        }
        signing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
        return true
    }

    private func stop() {
        asking?.cancel()
        resting?.cancel()
        releasing?.cancel()
        (asking, resting, releasing) = (nil, nil, nil)
        follow?.invalidate()
        follow = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        settled = false
    }
}
