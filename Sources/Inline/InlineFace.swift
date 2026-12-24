import AppKit

/// 描红 as a face: the word itself in the page's own line, coloured until it's written, and a few of the
/// other readings beside it once the hand rests. What there is to choose and what the keys do is
/// InlineChoices'; where and how it's drawn, InlineComposer's.
@MainActor
final class InlineFace: Face {
    private unowned let engine: InputEngine
    private let composer = InlineComposer()

    /// Which input `composer.choices` are about.
    private struct Subject: Equatable { var input: String, chosen: Int, caret: Int? }
    private var subject: Subject?
    /// Something is being composed here.
    private var live = false
    /// Where Rime's highlight was left.
    private var highlighted = 0

    init(_ engine: InputEngine) {
        self.engine = engine
        composer.refused = { [weak self] why in
            self?.live = false
            self?.engine.fallBack(why)
        }
        composer.restated = { [weak self] in self?.change(.choose) }
    }

    /// They stand in a row, whatever the bar does.
    var vertical: Bool { false }

    var choices: InlineChoices? { live ? composer.choices : nil }

    /// The model's word in the line. (One that Rime has as well, further on, is highlighted there.)
    var standing: String? {
        guard live, let choices = composer.choices, choices.word.isModels, choices.place(of: choices.word) == nil else { return nil }
        return choices.word.text
    }

    func begin(caret: NSRect?) {
        guard let sink = engine.sink else { return }
        (subject, live) = (nil, true)
        composer.begin(in: sink, app: engine.clientBundleID, caret: caret)
    }

    // MARK: - Showing

    func show(_ input: Composition, news: Bool) {
        let st = input.state
        guard !st.candidates.isEmpty else {
            let was = subject
            subject = Subject(input: st.input, chosen: 0, caret: nil)
            if !news { composer.show(st, nil, cause: cause(st.input, since: was), pick: { _ in }) }
            return
        }
        let now = Subject(input: st.input, chosen: st.segment.location, caret: input.caretAtEnd ? nil : st.caret)
        if now == subject, var choices = composer.choices {
            choices.hear(input.suggestions?.texts ?? [], awaited: input.awaited)
            // A key of Rime's own moved its highlight: by a page, it's the user's own key for that; or else
            // the word goes with it.
            if !news, st.place != highlighted {
                if abs(st.place - highlighted) >= min(st.pageSize, 5) { _ = choices.look(st.place > highlighted ? 1 : -1) } else { choices.follow(st.place) }
                composer.show(choices)
                return change(.choose)
            }
            return composer.show(choices)
        }
        let texts = st.candidates.map(\.text)
        let lead = Lead.of(texts, firstComposed: st.candidates[0].composed, suggestions: input.suggestions, habit: input.habit)
        var choices = InlineChoices(texts, lead: lead, suggestions: input.suggestions?.texts ?? [], awaited: input.awaited, apart: !input.caretAtEnd) { [weak self] in
            self?.engine.candidates(from: $0, count: $1).map(\.text) ?? []
        }
        choices.labels = Self.keys(st).enumerated().map { st.candidates[safe: $0]?.label ?? $1 }
        let cause = cause(st.input, since: subject)
        subject = now
        highlighted = st.place
        show(choices, cause)
    }

    private func cause(_ input: String, since was: Subject?) -> InlineComposer.Cause {
        guard let was, was.input != input else { return was == nil ? .type : .choose }
        return input.count < was.input.count ? .delete : .type
    }

    /// Shows `choices`, with Rime's highlight on the word: it's what Space takes, and Rime divides the input by it.
    private func show(_ choices: InlineChoices, _ cause: InlineComposer.Cause) {
        if let place = choices.place(of: choices.word), place != highlighted {
            engine.highlight(place)
            highlighted = place
        }
        composer.show(engine.composition.state, choices, cause: cause) { [weak self] entry in
            switch entry {
            case .word(let text): self?.take(self?.composer.choices?.sight.first { $0.text == text })
            case .look(let way): self?.look(way)
            }
        }
    }

    /// Shows the same input again, as the hand rests or chooses.
    private func change(_ cause: InlineComposer.Cause) {
        guard live, let choices = composer.choices else { return }
        show(choices, cause)
    }

    // MARK: - Keys

    func key(_ sym: Int32, _ flags: NSEvent.ModifierFlags, _ input: Composition) -> Bool? {
        guard live, let choices = composer.choices, flags.isDisjoint(with: [.command, .control, .option]) else { return nil }
        let plain = flags.isDisjoint(with: [.shift])
        switch sym {
        case Key.down, Key.pageDown: look(1)
        case Key.up, Key.pageUp: look(-1)
        case Key.equal where plain && Self.isPinyin(input.state.input): look(1)
        case Key.minus where plain && Self.isPinyin(input.state.input): look(-1)
        // Among the letters, ← and → are the caret's; and from the first word ← goes back to them.
        case Key.right where plain && !choices.apart: step(1)
        case Key.left where plain && !choices.apart:
            guard !step(-1) else { return true }
            engine.highlight(0)  // (from any other, Rime's ← goes to the candidate before)
            highlighted = 0
            return nil
        case Key.home where plain && !choices.apart: return restart() ? true : nil
        case Key.space where plain: return space(choices)
        case Key.tab where plain:
            // The model's reading; while it's still being asked, nothing: what Tab does isn't to depend on
            // whether the answer has come. Without it, Rime's.
            if let reading = choices.models1st { take(reading) } else if !choices.awaited, input.suggestions == nil { return nil }
        default: return pick(sym, choices, input)
        }
        return true
    }

    /// An input that's nothing but pinyin: in others (v1, cC1+2) figures and signs are part of it.
    private static func isPinyin(_ input: String) -> Bool { input != "v" && input.allSatisfy { $0 == "'" || $0.isASCII && $0.isLowercase } }

    /// The keys that pick the first, the second and so on: the user's own, and after those the figures left.
    private static func keys(_ st: RimeState) -> [String] { st.selectKeys + RimeState.digits.filter { !st.selectKeys.contains($0) } }

    private func space(_ choices: InlineChoices) -> Bool? {
        if let word = standing {
            engine.write(word)
            return true
        }
        engine.noteChoice(choices.word.text)
        return nil  // Rime takes its highlighted candidate
    }

    /// The keys with numbers. One that none in sight has does nothing: it isn't to write what can't be seen.
    private func pick(_ sym: Int32, _ choices: InlineChoices, _ input: Composition) -> Bool? {
        guard let key = KeyMap.character(sym), Self.isPinyin(input.state.input), let at = Self.keys(input.state).firstIndex(of: key) else { return nil }
        take(choices.reading(at + 1))
        return true
    }

    private func take(_ reading: InlineChoices.Reading?) {
        guard let reading, let choices = composer.choices else { return }
        if let place = choices.place(of: reading) { engine.take(place) } else { engine.write(reading.text) }
    }

    /// The next few, or those before. Asked for before the hand has rested, they come at once, from the first.
    private func look(_ way: Int) {
        guard composer.settled else { return way > 0 ? composer.settle() : () }
        guard var choices = composer.choices else { return }
        let word = choices.word
        guard choices.look(way) else { return }
        choices.word == word ? composer.show(choices) : show(choices, .choose)
    }

    @discardableResult
    private func step(_ way: Int) -> Bool {
        guard var choices = composer.choices, choices.step(way) || way > 0 else { return false }
        show(choices, .choose)
        return true
    }

    private func restart() -> Bool {
        guard var choices = composer.choices, choices.restart() else { return false }
        show(choices, .choose)
        return true
    }

    // MARK: - The word written

    func wrote(_ text: String, quiet: Bool) {
        guard live else { return }
        (live, subject) = (false, nil)
        if composer.works { InlineApps.shared.note(nil, in: engine.clientBundleID) }
        if quiet { composer.end(clearing: true) } else { composer.written() }
        // Part of the input is still being composed: it goes on from here as a word of its own.
        if engine.composition.state.isComposing { begin(caret: nil) }
    }

    func leave() {
        subject = nil
        guard live else { return }
        live = false
        composer.end(clearing: true)
    }

    // MARK: - Signs

    /// 中 in the ink that Chinese is composed in, A in the page's own: English goes straight into it.
    func sign(chinese: Bool, near caret: NSRect) -> Bool {
        guard !live else { return true }
        return composer.sign(chinese ? "中" : "A", ink: chinese ? .own : .page, at: caret, in: engine.sink)
    }

    func say(_ text: String, near caret: NSRect) -> Bool {
        guard !live else { return true }
        return composer.sign(text, ink: .page, at: caret, in: engine.sink, for: 1.8)
    }
}
