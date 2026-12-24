import AppKit

/// Per-client input logic: feeds keys to a Rime session, asks the model, and writes the outcome into the
/// sink. What's shown, and what the keys that choose do, is up to a face (see Face).
@MainActor
final class InputEngine {
    weak var sink: TextSink? {
        // Another text field: whatever Luma knew about the text before the caret is gone.
        didSet { if sink !== oldValue { context.reset() } }
    }

    /// Bundle identifier of the active client app, used for per-app AI privacy exclusions.
    var clientBundleID: String?

    private var session: RimeSessionId = 0
    private var lastFlags: NSEvent.ModifierFlags = []
    private var hasMarked = false
    private var lastAscii: Bool?
    private var resetObserver: NSObjectProtocol?
    private var settingsObserver: NSObjectProtocol?
    /// Settings the session carries changed since they were last applied.
    private var optionsStale = true
    private var lastDeployingNotice = Date.distantPast

    /// Luma's own record of the text before the caret, for apps that don't share theirs.
    private var context = TypingContext()
    /// The text before the caret as the current input began, from the document or Luma's record.
    private var compositionContext: String?

    private lazy var bar = BarFace(self)
    private lazy var inline = InlineFace(self)
    /// How the word being typed is shown. Decided afresh for each word: 描红 if it's chosen and the
    /// field can carry it, else the candidate bar.
    private(set) var style = LumaStyle.bar
    private var face: Face { style == .inline ? inline : bar }

    /// What 描红 has to choose from at the moment (for checks).
    var choices: InlineChoices? { style == .inline ? inline.choices : nil }

    init() {
        resetObserver = NotificationCenter.default.addObserver(
            forName: Rime.willResetNotification, object: nil, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleRimeReset() }
        }
        settingsObserver = NotificationCenter.default.addObserver(
            forName: LumaSettings.didChangeNotification, object: nil, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.optionsStale = true }
        }
    }

    deinit {
        for observer in [resetObserver, settingsObserver].compactMap({ $0 }) {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func handleRimeReset() {
        forgetAssist()
        if hasMarked {
            sink?.setMarked(NSAttributedString(string: ""), caret: 0)
            hasMarked = false
        }
        session = 0
        compositionContext = nil
        face.leave()
    }

    func close() {
        face.leave()
        if session != 0 { Rime.shared.destroy(session) }
        session = 0
        assistTask?.cancel()
        for observer in [resetObserver, settingsObserver].compactMap({ $0 }) {
            NotificationCenter.default.removeObserver(observer)
        }
        resetObserver = nil
        settingsObserver = nil
    }

    private func ensureSession() -> Bool {
        guard Rime.shared.isReady else { return false }
        if !Rime.shared.exists(session) {
            session = Rime.shared.createSession()
            applyOptions()
            // Apps the user wants in English start there; Shift still switches as usual.
            if let app = clientBundleID, LumaSettings.englishApps.contains(app) {
                Rime.shared.setOption(session, "ascii_mode", true)
            }
        }
        return session != 0
    }

    /// Hands the session the settings it carries.
    func applyOptions() {
        guard Rime.shared.exists(session) else { return }
        Rime.shared.setOption(session, "luma_typo_off", !LumaSettings.typoCorrection)
        Rime.shared.setOption(session, "emoji", LumaSettings.emoji)
        Rime.shared.setOption(session, "ascii_punct", !LumaSettings.chinesePunctuation)
        // In a row, ← and → move along the candidates; one under another, ↑ and ↓.
        Rime.shared.setOption(session, "_horizontal", !face.vertical)
        Rime.shared.setOption(session, "_linear", !face.vertical)
        optionsStale = false
    }

    // MARK: - Mode

    /// The mode (中 or A) last shown on screen, by the switch or on coming into a field.
    private static var shownChinese: Bool?
    private static var focusing: DispatchWorkItem?
    /// The engine something is being composed in. (Every text field and app has its own.)
    private static weak var composing: InputEngine?

    /// A text field came into focus. If its mode (中 or A) isn't the one last on screen, say so at
    /// the caret, so typing never starts in the wrong one unawares.
    func activated() {
        guard ensureSession() else { return }
        let ascii = Rime.shared.state(session).isAscii
        lastAscii = ascii
        guard LumaSettings.showModeOnFocus else { return }
        Self.focusing?.cancel()
        guard let shown = Self.shownChinese else { return Self.shownChinese = !ascii }
        guard shown == ascii else { return }
        // Once the app has put the caret there. No caret to show it at: not at all.
        let work = DispatchWorkItem { [weak self] in
            guard let self, Self.composing == nil || Self.composing === self,
                  let caret = self.sink?.wordBegins(), caret.isOnScreen else { return }
            self.sign(chinese: !ascii, near: caret)
        }
        Self.focusing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    /// Says which mode it is now, at the caret; `after` something has been written, once the field has caught up.
    private func signMode(after delay: Double) {
        guard let ascii = lastAscii else { return }
        guard delay > 0 else { return sign(chinese: ascii, near: sink?.wordBegins() ?? .zero) }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, let now = self.lastAscii, now != ascii, Self.composing !== self else { return }
            self.sign(chinese: !now, near: self.sink?.wordBegins() ?? .zero)
        }
    }

    private func sign(chinese: Bool, near caret: NSRect) {
        Self.shownChinese = chinese
        if wantsInline, inline.sign(chinese: chinese, near: caret) { return }
        _ = bar.sign(chinese: chinese, near: caret)
    }

    private func say(_ text: String, near caret: NSRect) {
        if wantsInline, inline.say(text, near: caret) { return }
        _ = bar.say(text, near: caret)
    }

    /// What Luma's own record says comes before the caret (for tests).
    var typingContext: String { context.current }

    // MARK: - Keys

    func handle(_ event: NSEvent) -> Bool {
        // A click in the text may put the caret anywhere: what was before it is no longer known.
        // The click itself belongs to the app.
        if event.type == .leftMouseDown {
            context.reset()
            return false
        }
        // While the dictionaries are being built, or the engine is down, keys go to the app as
        // they are: say why there are no candidates rather than type letters silently.
        if !Rime.shared.isReady {
            if event.type == .keyDown,
               let ch = event.characters, ch.count == 1, ch.first!.isASCII, ch.first!.isLetter,
               event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
               Date().timeIntervalSince(lastDeployingNotice) > 2.5,
               let sink {
                lastDeployingNotice = Date()
                say(L10n.t("status.deploying", fallback: "正在准备词库…"), near: sink.wordBegins())
            }
            return false
        }
        guard ensureSession() else { return false }
        if optionsStale { applyOptions() }  // toggled from the menu or Preferences window
        switch event.type {
        case .keyDown: return keyDown(event)
        case .flagsChanged: flagsChanged(event); return false
        default: return false
        }
    }

    /// A letter was typed with Shift held, so releasing Shift must not toggle 中/英.
    private var shiftUsedForLetter = false

    private func keyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let before = Rime.shared.state(session)
        let composing = before.isComposing
        // Shift + letter with nothing being composed types the capital straight into the text,
        // like any keyboard. (rime-ice would otherwise open an English word menu for it.) While
        // composing, Rime keeps it so mixed input like "wo" + "I" still works.
        if flags.intersection([.shift, .control, .option, .command]) == .shift,
           let ch = event.characters, ch.count == 1, ch.first!.isASCII, ch.first!.isUppercase, !composing {
            shiftUsedForLetter = true
            context.append(ch)
            return false  // the app inserts the letter itself
        }
        // Option + key types the layout's symbol (Option+[ “, Option+Shift+[ ”, Option+3 £ …);
        // that belongs to the app. Commit what's being composed first, as punctuation does,
        // so the symbol lands after it instead of replacing the pinyin. Option + an arrow, Home,
        // End or the like moves the caret by words or lines: the same goes for it, except that
        // what came before the caret is no longer known.
        if flags.contains(.option), flags.isDisjoint(with: [.command, .control]), let ch = event.characters {
            let moves = ch.unicodeScalars.first.map(KeyMap.isFunctionKey) ?? false
            if moves || KeyMap.isText(ch) {
                if composing { commitStanding() }
                if moves { context.reset() } else { context.append(ch) }
                return false
            }
        }
        guard let sym = KeyMap.keysym(for: event) else { return false }
        if composing, let handled = face.key(sym, flags, composition(before)) { return handled }
        // A mark ends the word and goes after it. Rime would write the candidate it has highlighted: when
        // it's the model's reading that stands to be taken, that's not the one.
        if composing, flags.isDisjoint(with: [.command, .control, .option]), let reading = face.standing, KeyMap.endsWord(sym) { write(reading) }
        let handled = Rime.shared.processKey(session, sym, KeyMap.mask(flags))
        refresh()
        if !composing && !handled { followPassthrough(event, sym, flags) }
        // Command shortcuts always belong to the app; Rime only sees them so a held Shift won't toggle modes.
        return flags.contains(.command) ? false : handled
    }

    /// Keeps Luma's record of the text in step with a key that went straight to the app.
    private func followPassthrough(_ event: NSEvent, _ sym: Int32, _ flags: NSEvent.ModifierFlags) {
        guard flags.isDisjoint(with: [.command, .control]) else { return context.reset() }  // a shortcut can change anything
        switch sym {
        case Key.backspace:  // with Option it takes a whole word
            if flags.contains(.option) { context.reset() } else { context.deleteBackward() }
        case Key.enter, Key.keypadEnter: context.append("\n")
        case Key.tab, Key.home...Key.end, Key.delete: context.reset()  // (Home, the arrows, Page Up and Down, End)
        case Key.escape: break
        default:
            if let ch = event.characters, KeyMap.isText(ch) { context.append(ch) }
        }
    }

    private func flagsChanged(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let changed = flags.symmetricDifference(lastFlags)
        lastFlags = flags
        guard let (sym, flag) = KeyMap.modifier(event.keyCode) else { return }
        let mask = KeyMap.mask(flags)
        if flag == .capsLock {
            _ = Rime.shared.processKey(session, sym, mask)
            _ = Rime.shared.processKey(session, sym, mask | RimeMask.release)
        } else {
            guard changed.contains(flag) else { return }
            let pressed = flags.contains(flag)
            if flag == .shift && pressed { shiftUsedForLetter = false }
            // Rime never saw the capitals typed with Shift held, so it would take this release
            // for a lone Shift tap and switch to English; skip it.
            if flag == .shift && !pressed && shiftUsedForLetter {
                shiftUsedForLetter = false
                return
            }
            _ = Rime.shared.processKey(session, sym, mask | (pressed ? 0 : RimeMask.release))
        }
        refresh()
    }

    // MARK: - What a face may ask for

    /// The input as it stands now.
    var composition: Composition { composition(Rime.shared.state(session)) }

    private func composition(_ st: RimeState) -> Composition {
        var input = Composition(state: st, suggestions: suggestions, asking: assistPending,
                                awaited: assistPinyin != nil && suggestions == nil && !assistDone)
        if LumaSettings.learnHabits, st.pageNo == 0, input.caretAtEnd {
            input.habit = compositionContext.flatMap { HabitMemory.shared.pick(st.candidates.map(\.text), after: $0) }
        }
        return input
    }

    /// Rime's candidates from the `start`th on, whatever page is up.
    func candidates(from start: Int, count: Int) -> [RimeCandidateItem] {
        Rime.shared.candidates(session, from: start, count: count)
    }

    /// Highlights a candidate, by its place among all of them: Space takes it, and Rime reads the input by it.
    func highlight(_ index: Int) {
        guard Rime.shared.exists(session) else { return }
        Rime.shared.highlight(session, index)
    }

    /// Takes a candidate, by its place among all of them.
    func take(_ index: Int) {
        guard ensureSession() else { return }
        noteChoice(Rime.shared.candidates(session, from: index, count: 1).first?.text)
        Rime.shared.select(session, index)
        refresh()
    }

    /// Writes a reading of the model's, which Rime doesn't have, for what's being composed.
    func write(_ reading: String) {
        guard let sink else { return }
        noteChoice(reading)
        Rime.shared.clearComposition(session)
        LumaSettings.debugLog("  commit [\(reading)] (AI)")
        sink.insert(reading)
        hasMarked = false
        didCommit(reading)
        face.wrote(reading, quiet: quietCommit)
        refresh()
    }

    /// Keeps the memory honest: picking a reading of long pinyin strengthens it, passing over a
    /// remembered one wears it down.
    func noteChoice(_ text: String?) {
        guard let s = suggestions, let text, s.pinyin.count >= 4 else { return }
        if s.texts.contains(text) {
            AIMemory.shared.remember(s.pinyin, text)
        } else if s.remembered, let remembered = s.texts.first {
            AIMemory.shared.wearDown(s.pinyin, remembered)
        }
    }

    /// Turns Rime's page, as its own keys do.
    func turnPage(_ way: Int) {
        guard ensureSession(), way != 0 else { return }
        _ = Rime.shared.processKey(session, way > 0 ? Key.pageDown : Key.pageUp, 0)
        refresh()
    }

    // MARK: - Writing

    /// The next commit isn't the user choosing a word (focus is leaving): nothing is made of it.
    private var quietCommit = false

    /// Writes whatever is being composed, e.g. when focus leaves the text field.
    func commitPending() {
        guard Rime.shared.exists(session), Rime.shared.state(session).isComposing else { return face.leave() }
        quietCommit = true
        commitStanding()
    }

    /// Writes the word that stands to be taken, whoever it is from.
    private func commitStanding() {
        if let reading = face.standing { return write(reading) }
        Rime.shared.commitComposition(session)
        refresh()
    }

    func refresh() {
        guard let sink else { return }
        defer { quietCommit = false }
        var wrote = false
        if let text = Rime.shared.consumeCommit(session) {
            wrote = true
            LumaSettings.debugLog("  commit [\(text)]")
            sink.insert(text)
            hasMarked = false
            didCommit(text)
            face.wrote(text, quiet: quietCommit)
        }

        let st = Rime.shared.state(session)
        if st.isComposing {
            // Read before the marked text goes in, so the caret is still where the input began.
            if compositionContext == nil {
                compositionContext = sink.textBeforeCaret(TypingContext.limit) ?? context.current
                if !st.isAscii, !AISettings.isExcluded(clientBundleID) { AIAssist.shared.warmUp() }
                setStyle(wantsInline ? .inline : .bar)
                face.begin(caret: wrote ? nil : sink.wordBegins())
            }
            Self.composing = self
            hasMarked = true
        } else {
            compositionContext = nil
            if Self.composing === self { Self.composing = nil }
            face.leave()
            if hasMarked {
                sink.setMarked(NSAttributedString(string: ""), caret: 0)
                hasMarked = false
            }
        }

        followAssist(st)
        if st.isComposing { face.show(composition(st), news: false) }

        if let last = lastAscii, last != st.isAscii { signMode(after: wrote ? 0.06 : 0) }
        lastAscii = st.isAscii
    }

    /// 描红 if the user wants it and it stands a chance here. The field then has the last word (see
    /// InlineComposer).
    private var wantsInline: Bool {
        LumaSettings.style == .inline && PageLayers.works && !NSWorkspace.shared.isVoiceOverEnabled
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency && InlineApps.shared.worthTrying(clientBundleID)
    }

    private func setStyle(_ next: LumaStyle) {
        guard style != next else { return }
        let was = face.vertical
        style = next
        if face.vertical != was { applyOptions() }
    }

    /// This field can't carry 描红: the word goes on in the candidate bar, letters in the line, as if it
    /// had begun there.
    func fallBack(_ why: InlineRefusal) {
        guard style == .inline, Rime.shared.exists(session) else { return }
        InlineApps.shared.note(why, in: clientBundleID)
        setStyle(.bar)
        let now = composition
        if now.state.isComposing { face.show(now, news: false) }
    }

    /// Something reached the text: learn from it and remember it as what comes before the caret.
    private func didCommit(_ text: String) {
        if LumaSettings.learnHabits { HabitMemory.shared.record(text, after: compositionContext ?? context.current) }
        context.append(text)
    }

    // MARK: - AI assist

    private var assistPinyin: String?, assistInput = ""
    private var suggestions: AISuggestions?
    private var assistPending = false
    /// It has answered, or won't.
    private var assistDone = false
    private var assistTask: Task<Void, Never>?

    private func forgetAssist() {
        assistTask?.cancel()
        assistPinyin = nil
        suggestions = nil
        (assistPending, assistDone) = (false, false)
    }

    /// The text before the caret the model may see, if the user allows it.
    private var assistContext: String? {
        guard AISettings.useContext, let text = compositionContext, !text.isEmpty else { return nil }
        return text
    }

    /// The pinyin worth asking about: plain letters with nothing picked yet and the caret at the
    /// end (moved back, the user is editing). Four letters or more on their own; with text
    /// before the caret to go on, a single syllable is enough.
    private func assistable(_ st: RimeState) -> String? {
        guard AISettings.config != nil, !AISettings.isExcluded(clientBundleID),
              st.isComposing, !st.isAscii, st.caret >= st.preedit.utf16.count else { return nil }
        let letters = st.preedit.filter { $0 != " " && $0 != "'" }
        guard letters.allSatisfy({ $0.isASCII && $0.isLetter }),
              letters.count >= (assistContext == nil ? 4 : 2) else { return nil }
        return letters.lowercased()
    }

    /// Starts over whenever the pinyin changes: a remembered word or a recent answer shows at
    /// once; otherwise the model is asked after a short pause in typing (longer for short
    /// pinyin, which is often still being typed), and its answer is dropped if the pinyin has
    /// moved on by the time it arrives.
    private func followAssist(_ st: RimeState) {
        let pinyin = assistable(st)
        // (By the keys typed: the preedit changes as the highlight moves onto a correction.)
        guard pinyin == nil ? assistPinyin != nil : st.input != assistInput || assistPinyin == nil else { return }
        forgetAssist()
        (assistPinyin, assistInput) = (pinyin, st.input)
        guard let pinyin else { return }

        // A remembered pick leads straight away when there's nothing before the caret to weigh
        // it against. With text before, the same pinyin may mean something else, so the model
        // decides, told what the user picked before.
        let context = assistContext
        let remembered = pinyin.count >= 4 ? AIMemory.shared.lookup(pinyin) : nil
        if let remembered, context == nil {
            suggestions = AISuggestions(pinyin: pinyin, texts: [remembered], atHand: true, remembered: true, sure: true, withContext: false)
            return
        }
        if let answer = AIAssist.shared.cached(pinyin, context: context) {
            assistDone = true
            take(answer, for: pinyin, atHand: true)
            return
        }
        let hints = st.candidates.prefix(5).map(\.text)
        assistTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(pinyin.count < 4 ? 500 : 300))
            guard !Task.isCancelled, let self else { return }
            self.assistPending = true
            self.showNews()
            let answer = try? await AIAssist.shared.suggest(pinyin, hints: hints, picked: remembered, context: context)
            guard !Task.isCancelled, self.assistPinyin == pinyin else { return }
            (self.assistPending, self.assistDone) = (false, true)
            if let answer { self.take(answer, for: pinyin, atHand: false) }
            self.showNews()
        }
    }

    /// Shows the same input with what the model has to say about it.
    private func showNews() {
        let now = composition
        if now.state.isComposing { face.show(now, news: true) }
    }

    private func take(_ answer: AIAnswer, for pinyin: String, atHand: Bool) {
        guard !answer.texts.isEmpty else { return }
        suggestions = AISuggestions(pinyin: pinyin, texts: answer.texts, atHand: atHand, remembered: false,
                                    sure: answer.sure, withContext: answer.context != nil)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
